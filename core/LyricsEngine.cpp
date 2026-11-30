#include "./LyricsEngine.h"
#include <QCryptographicHash>
#include <QDateTime>
#include <QDebug>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QStringList>
#include <QThread>
#include <QUrlQuery>
#include <algorithm>
#include <climits>
#ifdef Q_OS_ANDROID
#include <QJniEnvironment>
#include <QJniObject>
#endif

namespace {
constexpr qint64 kLeadMs = 250;
constexpr qint64 kToleranceMs = 5000;
constexpr qint64 kNoneTtl = 7 * 24 * 3600;
constexpr qint64 kPoolScore = 3000;
constexpr int kWaitMs = 3000;

QList<LyricsEngine::Line> parseLrc(const QString &text) {
  static const QRegularExpression stamp(
      QStringLiteral(R"(\[(\d+):(\d+(?:[.:]\d+)?)\])"));
  QList<LyricsEngine::Line> out;
  const QStringList rows = text.split(QLatin1Char('\n'));
  for (const QString &row : rows) {
    QList<qint64> times;
    qsizetype last = 0;
    auto it = stamp.globalMatch(row);
    while (it.hasNext()) {
      const auto m = it.next();
      if (m.capturedStart() != last)
        break;
      QString sec = m.captured(2);
      sec.replace(QLatin1Char(':'), QLatin1Char('.'));
      times << m.captured(1).toLongLong() * 60000 +
                   qRound64(sec.toDouble() * 1000.0);
      last = m.capturedEnd();
    }
    if (times.isEmpty())
      continue;
    const QString body = row.mid(last).trimmed();
    for (qint64 t : std::as_const(times))
      out.append({t, body});
  }
  std::stable_sort(out.begin(), out.end(),
                   [](const auto &a, const auto &b) { return a.ms < b.ms; });
  return out;
}

QString fold(const QString &s) {
  const QString n = s.normalized(QString::NormalizationForm_D).toLower();
  QString out;
  bool space = true;
  for (QChar c : n) {
    if (c.category() == QChar::Mark_NonSpacing)
      continue;
    if (c.isLetterOrNumber()) {
      out += c;
      space = false;
    } else if (!space) {
      out += QLatin1Char(' ');
      space = true;
    }
  }
  return out.trimmed();
}

bool junkAlbum(const QString &album) {
  const QString f = fold(album);
  if (f.isEmpty() || f == QLatin1String("null"))
    return true;
  static const QStringList bad = {
      QStringLiteral("billboard"), QStringLiteral("top 100"),
      QStringLiteral("year end"),  QStringLiteral("collection"),
      QStringLiteral("hits"),      QStringLiteral("playlist"),
      QStringLiteral("best of"),   QStringLiteral("various")};
  for (const QString &b : bad)
    if (f.contains(b))
      return true;
  return false;
}

int textScore(const QString &want, const QString &have, int near, int far) {
  const QString w = fold(want);
  const QString h = fold(have);
  if (w.isEmpty() || w == h)
    return 0;
  if (h.contains(w) || w.contains(h))
    return near;
  return far;
}

int plainLineCount(const QString &text) {
  int n = 0;
  const QStringList rows = text.split(QLatin1Char('\n'));
  for (const QString &r : rows)
    if (!r.trimmed().isEmpty())
      ++n;
  return n;
}

int syncedLineCount(const QString &text) {
  int n = 0;
  const auto parsed = parseLrc(text);
  for (const auto &l : parsed)
    if (!l.text.isEmpty())
      ++n;
  return n;
}

QString digest(const QString &s) {
  return QString::fromLatin1(
      QCryptographicHash::hash(s.toUtf8(), QCryptographicHash::Md5).toHex());
}

QString safeName(const QString &s) {
  QString out;
  for (QChar c : s) {
    if (c.unicode() < 32 || QStringLiteral("/\\:*?\"<>|[]").contains(c))
      out += QLatin1Char(' ');
    else
      out += c;
  }
  out = out.simplified();
  if (out.size() > 80)
    out = out.left(80).trimmed();
  return out.isEmpty() ? QStringLiteral("track") : out;
}
} // namespace

LyricsEngine::LyricsEngine(QObject *parent) : QObject(parent) {
  m_wait.setSingleShot(true);
  m_wait.setInterval(kWaitMs);
  connect(&m_wait, &QTimer::timeout, this, [this] {
    if (m_pending)
      begin();
  });
}

QVariantList LyricsEngine::lines() const {
  QVariantList out;
  out.reserve(m_lines.size());
  for (const Line &l : m_lines)
    out.append(QVariantMap{{QStringLiteral("time"), l.ms},
                           {QStringLiteral("text"), l.text}});
  return out;
}

QString LyricsEngine::cachePath() const { return m_path; }

QString LyricsEngine::legacyPath() const {
  return QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) +
         QStringLiteral("/lyrics/") + digest(m_key) + QStringLiteral(".json");
}

void LyricsEngine::resolvePath() {
  const QString dir =
      QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) +
      QStringLiteral("/lyrics");
  const QString tail = QStringLiteral(" [") +
                       m_key.section(QLatin1Char('/'), -1) +
                       QStringLiteral("].json");
  QString name;
  const QStringList files =
      QDir(dir).entryList({QStringLiteral("*.json")}, QDir::Files);
  for (const QString &f : files) {
    if (f.endsWith(tail)) {
      name = f;
      break;
    }
  }
  if (name.isEmpty())
    name = safeName(m_artist.isEmpty()
                        ? m_title
                        : m_artist + QStringLiteral(" - ") + m_title) +
           tail;
  m_path = dir + QLatin1Char('/') + name;
  const QString old = legacyPath();
  if (!QFile::exists(m_path) && QFile::exists(old)) {
    QDir().mkpath(dir);
    QFile::rename(old, m_path);
    QFile::rename(old + QStringLiteral(".off"),
                  m_path + QStringLiteral(".off"));
  }
}

QString LyricsEngine::offsetPath() const {
  return cachePath() + QStringLiteral(".off");
}

QString LyricsEngine::editPath() const {
  return cachePath() + QStringLiteral(".edit");
}

int LyricsEngine::readOffset() const {
  QFile f(offsetPath());
  if (!f.open(QIODevice::ReadOnly))
    return 0;
  return f.readAll().trimmed().toInt();
}

void LyricsEngine::setOffset(int ms) {
  if (m_key.isEmpty())
    return;
  ms = qBound(-600000, ms, 600000);
  if (ms == m_offset)
    return;
  m_offset = ms;
  if (ms == 0) {
    QFile::remove(offsetPath());
  } else {
    QDir().mkpath(QFileInfo(offsetPath()).absolutePath());
    QFile f(offsetPath());
    if (f.open(QIODevice::WriteOnly | QIODevice::Truncate))
      f.write(QByteArray::number(ms));
  }
  emit offsetChanged();
  refreshLine();
}

void LyricsEngine::syncLine(int index, qint64 positionMs) {
  if (index < 0 || index >= m_lines.size())
    return;
  setOffset(int(positionMs - m_lines[index].ms));
}

void LyricsEngine::setEdited(bool on) {
  if (m_edited == on)
    return;
  m_edited = on;
  emit editedChanged();
}

void LyricsEngine::loadEdits() {
  m_anchors.clear();
  bool on = false;
  QFile f(editPath());
  if (!m_lines.isEmpty() && f.open(QIODevice::ReadOnly)) {
    const QJsonObject o = QJsonDocument::fromJson(f.readAll()).object();
    const QJsonArray rows = o.value(QStringLiteral("lines")).toArray();
    if (o.value(QStringLiteral("src")).toString() == digest(m_synced) &&
        rows.size() == m_lines.size()) {
      for (int i = 0; i < rows.size(); ++i) {
        const QJsonArray r = rows.at(i).toArray();
        m_lines[i].ms = qint64(r.at(0).toDouble());
        m_lines[i].text = r.at(1).toString();
      }
      const QJsonArray an = o.value(QStringLiteral("anchors")).toArray();
      for (const QJsonValue &a : an)
        m_anchors.append(a.toInt());
      on = true;
    }
  }
  setEdited(on);
}

void LyricsEngine::saveEdits() {
  if (!m_edited) {
    QFile::remove(editPath());
    return;
  }
  QJsonArray rows;
  for (const Line &l : std::as_const(m_lines))
    rows.append(QJsonArray{double(l.ms), l.text});
  QJsonArray an;
  for (int a : std::as_const(m_anchors))
    an.append(a);
  QDir().mkpath(QFileInfo(editPath()).absolutePath());
  QFile f(editPath());
  if (f.open(QIODevice::WriteOnly | QIODevice::Truncate))
    f.write(QJsonDocument(QJsonObject{{QStringLiteral("src"), digest(m_synced)},
                                      {QStringLiteral("lines"), rows},
                                      {QStringLiteral("anchors"), an}})
                .toJson(QJsonDocument::Compact));
}

void LyricsEngine::touch() {
  setEdited(true);
  saveEdits();
  emit linesChanged();
  refreshLine();
}

void LyricsEngine::setLineTime(int index, qint64 ms) {
  if (index < 0 || index >= m_lines.size())
    return;
  const qint64 lo = index > 0 ? m_lines[index - 1].ms : 0;
  const qint64 hi =
      index + 1 < m_lines.size() ? m_lines[index + 1].ms : LLONG_MAX;
  ms = qBound(lo, ms, hi);
  if (ms == m_lines[index].ms)
    return;
  m_lines[index].ms = ms;
  touch();
}

void LyricsEngine::shiftFrom(int index, qint64 delta) {
  if (index < 0 || index >= m_lines.size() || delta == 0)
    return;
  const qint64 lowest = index > 0 ? m_lines[index - 1].ms : 0;
  delta = qMax(delta, lowest - m_lines[index].ms);
  if (delta == 0)
    return;
  for (int k = index; k < m_lines.size(); ++k)
    m_lines[k].ms += delta;
  touch();
}

void LyricsEngine::anchorLine(int index, qint64 ms) {
  if (index < 0 || index >= m_lines.size())
    return;
  ms = qMax<qint64>(0, ms);
  const qint64 old = m_lines[index].ms;
  const qint64 d = ms - old;
  int prev = -1, next = -1;
  for (int a : std::as_const(m_anchors)) {
    if (a < index)
      prev = a;
    else if (a > index && next < 0)
      next = a;
  }
  for (int k = 0; k < index; ++k) {
    qreal w = 1.0;
    if (prev >= 0) {
      if (k <= prev)
        continue;
      const qint64 t0 = m_lines[prev].ms;
      w = old > t0 ? qreal(m_lines[k].ms - t0) / qreal(old - t0) : 1.0;
    }
    m_lines[k].ms =
        qMax<qint64>(0, m_lines[k].ms + qRound64(d * qBound(0.0, w, 1.0)));
  }
  for (int k = index + 1; k < m_lines.size(); ++k) {
    qreal w = 1.0;
    if (next >= 0) {
      if (k >= next)
        break;
      const qint64 t1 = m_lines[next].ms;
      w = t1 > old ? 1.0 - qreal(m_lines[k].ms - old) / qreal(t1 - old) : 0.0;
    }
    m_lines[k].ms =
        qMax<qint64>(0, m_lines[k].ms + qRound64(d * qBound(0.0, w, 1.0)));
  }
  m_lines[index].ms = ms;
  for (int k = 1; k < m_lines.size(); ++k)
    if (m_lines[k].ms < m_lines[k - 1].ms)
      m_lines[k].ms = m_lines[k - 1].ms;
  if (!m_anchors.contains(index)) {
    m_anchors.append(index);
    std::sort(m_anchors.begin(), m_anchors.end());
  }
  touch();
}

void LyricsEngine::editText(int index, const QString &text) {
  if (index < 0 || index >= m_lines.size())
    return;
  const QString t = text.trimmed();
  if (t == m_lines[index].text)
    return;
  m_lines[index].text = t;
  touch();
}

void LyricsEngine::resetEdits() {
  QFile::remove(editPath());
  m_anchors.clear();
  m_lines = parseLrc(m_synced);
  setEdited(false);
  emit linesChanged();
  refreshLine();
}

void LyricsEngine::setState(State s) {
  if (m_state == s)
    return;
  m_state = s;
  emit stateChanged();
}

void LyricsEngine::reset() {
  m_fallback = QJsonObject();
  ++m_gen;
  m_wait.stop();
  m_pending = false;
  const bool had = !m_lines.isEmpty() || !m_plain.isEmpty();
  m_lines.clear();
  m_plain.clear();
  m_synced.clear();
  m_anchors.clear();
  setEdited(false);
  if (had)
    emit linesChanged();
  if (m_currentLine != -1) {
    m_currentLine = -1;
    emit currentLineChanged();
  }
}

void LyricsEngine::clear() {
  reset();
  m_key.clear();
  m_path.clear();
  if (m_offset != 0) {
    m_offset = 0;
    emit offsetChanged();
  }
  m_duration = 0;
  setState(Idle);
}

void LyricsEngine::setTrack(const QString &key, const QString &title,
                            const QString &artist, const QString &album) {
  if (key == m_key && (m_state != Idle || !m_active))
    return;
  reset();
  m_key = key;
  m_title = title;
  m_artist = artist;
  m_album = album;
  m_path.clear();
  m_duration = 0;
  if (m_offset != 0) {
    m_offset = 0;
    emit offsetChanged();
  }
  if (m_active)
    load();
}

void LyricsEngine::setActive(bool on) {
  if (m_active == on)
    return;
  m_active = on;
  emit activeChanged();
  if (on && !m_key.isEmpty() && m_state == Idle)
    load();
}

void LyricsEngine::load() {
  resolvePath();
  const int off = readOffset();
  if (off != m_offset) {
    m_offset = off;
    emit offsetChanged();
  }
  QFile f(cachePath());
  if (f.open(QIODevice::ReadOnly)) {
    const QJsonObject o = QJsonDocument::fromJson(f.readAll()).object();
    f.close();
    if (!o.value(QStringLiteral("none")).toBool()) {
      apply(o);
      return;
    }
    if (QDateTime::currentSecsSinceEpoch() -
            qint64(o.value(QStringLiteral("at")).toDouble()) <
        kNoneTtl) {
      setState(NotFound);
      return;
    }
  }
  m_pending = true;
  setState(Loading);
  m_wait.start();
}

void LyricsEngine::retry() {
  if (m_key.isEmpty() || m_state == Loading)
    return;
  QFile::remove(cachePath());
  reset();
  m_pending = true;
  setState(Loading);
  m_wait.start();
}

void LyricsEngine::setDuration(qint64 ms) {
  if (ms <= 0)
    return;
  m_duration = ms;
  if (m_pending)
    begin();
}

void LyricsEngine::begin() {
  m_pending = false;
  m_wait.stop();
  if (m_duration > 0 && !m_album.isEmpty()) {
    QUrl url(QStringLiteral("https://lrclib.net/api/get"));
    QUrlQuery q;
    q.addQueryItem(QStringLiteral("track_name"), m_title);
    q.addQueryItem(QStringLiteral("artist_name"), m_artist);
    q.addQueryItem(QStringLiteral("album_name"), m_album);
    q.addQueryItem(QStringLiteral("duration"),
                   QString::number(qRound(m_duration / 1000.0)));
    url.setQuery(q);
    fetch(url, m_gen, false);
  } else {
    search();
  }
}

void LyricsEngine::search() {
  QUrl url(QStringLiteral("https://lrclib.net/api/search"));
  QUrlQuery q;
  q.addQueryItem(QStringLiteral("track_name"), m_title);
  if (!m_artist.isEmpty())
    q.addQueryItem(QStringLiteral("artist_name"), m_artist);
  url.setQuery(q);
  fetch(url, m_gen, true);
}

void LyricsEngine::fetch(const QUrl &url, int gen, bool isSearch) {
  const QString u = url.toString(QUrl::FullyEncoded);
  auto *t = QThread::create([this, u, gen, isSearch] {
    QString res;
#ifdef Q_OS_ANDROID
    QJniEnvironment env;
    QJniObject r = QJniObject::callStaticObjectMethod(
        "com/safalski/evernight/LyricsHttp", "get",
        "(Ljava/lang/String;)Ljava/lang/String;",
        QJniObject::fromString(u).object<jstring>());
    env.checkAndClearExceptions();
    if (r.isValid())
      res = r.toString();
#endif
    QMetaObject::invokeMethod(
        this, [this, res, gen, isSearch] { onReply(res, gen, isSearch); },
        Qt::QueuedConnection);
  });
  connect(t, &QThread::finished, t, &QObject::deleteLater);
  t->start();
}

QJsonObject LyricsEngine::pick(const QJsonArray &arr) const {
  struct Candidate {
    QJsonObject obj;
    qint64 score;
    int content;
    bool synced;
  };

  QHash<int, int> votes;
  for (const QJsonValue &v : arr) {
    const QJsonObject o = v.toObject();
    if (!o.value(QStringLiteral("syncedLyrics")).toString().isEmpty())
      votes[qRound(o.value(QStringLiteral("duration")).toDouble())]++;
  }

  const QString wantAlbum = fold(m_album);
  QList<Candidate> cands;
  for (const QJsonValue &v : arr) {
    const QJsonObject o = v.toObject();
    const QString syncedText =
        o.value(QStringLiteral("syncedLyrics")).toString();
    const QString plainText = o.value(QStringLiteral("plainLyrics")).toString();
    const bool synced = !syncedText.isEmpty();
    const bool inst = o.value(QStringLiteral("instrumental")).toBool();
    if (!synced && plainText.isEmpty() && !inst)
      continue;

    const double dur = o.value(QStringLiteral("duration")).toDouble();
    qint64 diff = 0;
    if (m_duration > 0) {
      diff = qAbs(qint64(dur * 1000) - m_duration);
      if (diff > kToleranceMs)
        continue;
    }

    qint64 score = diff;
    score += textScore(m_title, o.value(QStringLiteral("trackName")).toString(),
                       1500, 4000);
    score += textScore(
        m_artist, o.value(QStringLiteral("artistName")).toString(), 1000, 4000);
    const QString album = o.value(QStringLiteral("albumName")).toString();
    if (!wantAlbum.isEmpty() && fold(album) == wantAlbum)
      score -= 1500;
    else if (junkAlbum(album))
      score += 2500;
    if (synced)
      score -= 300 * qMin(4, votes.value(qRound(dur)) - 1);

    cands.append(
        {o, score,
         synced ? syncedLineCount(syncedText) : plainLineCount(plainText),
         synced});
  }

  if (cands.isEmpty())
    return {};

  const bool anySynced =
      std::any_of(cands.cbegin(), cands.cend(),
                  [](const Candidate &c) { return c.synced; });
  QList<Candidate> tier;
  for (const Candidate &c : std::as_const(cands))
    if (c.synced == anySynced)
      tier.append(c);

  const qint64 lowest =
      std::min_element(tier.cbegin(), tier.cend(),
                       [](const Candidate &a, const Candidate &b) {
                         return a.score < b.score;
                       })
          ->score;

  const Candidate *best = nullptr;
  for (const Candidate &c : std::as_const(tier)) {
    if (c.score > lowest + kPoolScore)
      continue;
    if (!best || c.content > best->content ||
        (c.content == best->content && c.score < best->score))
      best = &c;
  }
  return best ? best->obj : QJsonObject();
}

void LyricsEngine::onReply(const QString &raw, int gen, bool isSearch) {
  if (gen != m_gen)
    return;
  const qsizetype nl = raw.indexOf(QLatin1Char('\n'));
  const int code = nl > 0 ? raw.left(nl).toInt() : 0;
  if (code != 200) {
    if (code == 404 && !isSearch)
      search();
    else if (code == 404) {
      if (!m_fallback.isEmpty())
        finish(m_fallback);
      else
        storeNone();
    } else if (!m_fallback.isEmpty())
      finish(m_fallback);
    else
      fail();
    return;
  }

  const QJsonDocument doc = QJsonDocument::fromJson(raw.mid(nl + 1).toUtf8());
  if (!isSearch) {
    if (!doc.isObject()) {
      fail();
      return;
    }
    const QJsonObject d = doc.object();
    const bool hasSynced =
        !d.value(QStringLiteral("syncedLyrics")).toString().isEmpty();
    if (hasSynced || d.value(QStringLiteral("instrumental")).toBool()) {
      finish(d);
      return;
    }
    m_fallback = d;
    search();
    return;
  }

  const QJsonObject best = pick(doc.array());
  const bool bestSynced =
      !best.value(QStringLiteral("syncedLyrics")).toString().isEmpty();
  if (bestSynced)
    finish(best);
  else if (!m_fallback.isEmpty())
    finish(m_fallback);
  else if (!best.isEmpty())
    finish(best);
  else
    storeNone();
}

void LyricsEngine::finish(const QJsonObject &obj) {
  qInfo() << "lyrics chose" << obj.value("id").toInt()
          << obj.value("albumName").toString()
          << obj.value("duration").toDouble() << "track" << m_duration;
  const QJsonObject o{{QStringLiteral("syncedLyrics"),
                       obj.value(QStringLiteral("syncedLyrics")).toString()},
                      {QStringLiteral("plainLyrics"),
                       obj.value(QStringLiteral("plainLyrics")).toString()},
                      {QStringLiteral("instrumental"),
                       obj.value(QStringLiteral("instrumental")).toBool()}};
  if (o[QStringLiteral("syncedLyrics")].toString().isEmpty() &&
      o[QStringLiteral("plainLyrics")].toString().isEmpty() &&
      !o[QStringLiteral("instrumental")].toBool()) {
    storeNone();
    return;
  }
  QDir().mkpath(QFileInfo(cachePath()).absolutePath());
  QFile f(cachePath());
  if (f.open(QIODevice::WriteOnly | QIODevice::Truncate))
    f.write(QJsonDocument(o).toJson(QJsonDocument::Compact));
  apply(o);
}

void LyricsEngine::storeNone() {
  QDir().mkpath(QFileInfo(cachePath()).absolutePath());
  QFile f(cachePath());
  if (f.open(QIODevice::WriteOnly | QIODevice::Truncate))
    f.write(
        QJsonDocument(QJsonObject{{QStringLiteral("none"), true},
                                  {QStringLiteral("at"),
                                   double(QDateTime::currentSecsSinceEpoch())}})
            .toJson(QJsonDocument::Compact));
  setState(NotFound);
}

void LyricsEngine::apply(const QJsonObject &o) {
  m_synced = o.value(QStringLiteral("syncedLyrics")).toString();
  m_lines = parseLrc(m_synced);
  m_plain = o.value(QStringLiteral("plainLyrics")).toString();
  loadEdits();
  m_currentLine = -1;
  emit linesChanged();
  emit currentLineChanged();
  if (!m_lines.isEmpty())
    setState(Synced);
  else if (!m_plain.isEmpty())
    setState(Plain);
  else if (o.value(QStringLiteral("instrumental")).toBool())
    setState(Instrumental);
  else
    setState(NotFound);
}

void LyricsEngine::fail() { setState(Error); }

void LyricsEngine::setPosition(qint64 ms) {
  m_lastPos = ms;
  refreshLine();
}

void LyricsEngine::refreshLine() {
  if (m_state != Synced || m_lines.isEmpty())
    return;
  const qint64 t = m_lastPos + kLeadMs - m_offset;
  const auto it =
      std::upper_bound(m_lines.begin(), m_lines.end(), t,
                       [](qint64 v, const Line &l) { return v < l.ms; });
  const int idx = int(it - m_lines.begin()) - 1;
  if (idx == m_currentLine)
    return;
  m_currentLine = idx;
  emit currentLineChanged();
}
