#include "./LyricsEngine.h"
#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QStandardPaths>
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

QString LyricsEngine::cachePath() const {
  const QString name = QString::fromLatin1(
      QCryptographicHash::hash(m_key.toUtf8(), QCryptographicHash::Md5)
          .toHex());
  return QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) +
         QStringLiteral("/lyrics/") + name + QStringLiteral(".json");
}

void LyricsEngine::setState(State s) {
  if (m_state == s)
    return;
  m_state = s;
  emit stateChanged();
}

void LyricsEngine::reset() {
  ++m_gen;
  m_wait.stop();
  m_pending = false;
  const bool had = !m_lines.isEmpty() || !m_plain.isEmpty();
  m_lines.clear();
  m_plain.clear();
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
  m_duration = 0;
  setState(Idle);
}

void LyricsEngine::setTrack(const QString &key, const QString &title,
                            const QString &artist, const QString &album) {
  if (key == m_key && m_state != Idle)
    return;
  reset();
  m_key = key;
  m_title = title;
  m_artist = artist;
  m_album = album;
  m_duration = 0;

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

void LyricsEngine::onReply(const QString &raw, int gen, bool isSearch) {
  if (gen != m_gen)
    return;
  const qsizetype nl = raw.indexOf(QLatin1Char('\n'));
  const int code = nl > 0 ? raw.left(nl).toInt() : 0;
  if (code != 200) {
    if (code == 404 && !isSearch)
      search();
    else if (code == 404)
      storeNone();
    else
      fail();
    return;
  }
  const QJsonDocument doc = QJsonDocument::fromJson(raw.mid(nl + 1).toUtf8());
  if (!isSearch) {
    if (doc.isObject())
      finish(doc.object());
    else
      fail();
    return;
  }
  QJsonObject best;
  int bestScore = INT_MAX;
  for (const QJsonValue &v : doc.array()) {
    const QJsonObject o = v.toObject();
    const bool synced =
        !o.value(QStringLiteral("syncedLyrics")).toString().isEmpty();
    const bool plain =
        !o.value(QStringLiteral("plainLyrics")).toString().isEmpty();
    const bool inst = o.value(QStringLiteral("instrumental")).toBool();
    if (!synced && !plain && !inst)
      continue;
    qint64 diff = 0;
    if (m_duration > 0) {
      diff =
          qAbs(qint64(o.value(QStringLiteral("duration")).toDouble() * 1000) -
               m_duration);
      if (diff > kToleranceMs)
        continue;
    }
    const int score = int(diff) + (synced ? 0 : 100000);
    if (score < bestScore) {
      bestScore = score;
      best = o;
    }
  }
  if (bestScore == INT_MAX)
    storeNone();
  else
    finish(best);
}

void LyricsEngine::finish(const QJsonObject &obj) {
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
  m_lines = parseLrc(o.value(QStringLiteral("syncedLyrics")).toString());
  m_plain = o.value(QStringLiteral("plainLyrics")).toString();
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
  if (m_state != Synced || m_lines.isEmpty())
    return;
  const qint64 t = ms + kLeadMs;
  const auto it =
      std::upper_bound(m_lines.begin(), m_lines.end(), t,
                       [](qint64 v, const Line &l) { return v < l.ms; });
  const int idx = int(it - m_lines.begin()) - 1;
  if (idx == m_currentLine)
    return;
  m_currentLine = idx;
  emit currentLineChanged();
}
