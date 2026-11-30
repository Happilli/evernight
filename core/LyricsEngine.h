#pragma once
#include <QJsonArray>
#include <QJsonObject>
#include <QList>
#include <QObject>
#include <QString>
#include <QTimer>
#include <QUrl>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

class LyricsEngine : public QObject {
  Q_OBJECT
  QML_ELEMENT
  QML_UNCREATABLE("owned by Controller")
  Q_PROPERTY(State state READ state NOTIFY stateChanged)
  Q_PROPERTY(QVariantList lines READ lines NOTIFY linesChanged)
  Q_PROPERTY(QString plain READ plain NOTIFY linesChanged)
  Q_PROPERTY(int currentLine READ currentLine NOTIFY currentLineChanged)
  Q_PROPERTY(int offset READ offset NOTIFY offsetChanged)
  Q_PROPERTY(bool edited READ edited NOTIFY editedChanged)
  Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)

public:
  enum State { Idle, Loading, Synced, Plain, Instrumental, NotFound, Error };
  Q_ENUM(State)

  struct Line {
    qint64 ms;
    QString text;
  };

  explicit LyricsEngine(QObject *parent = nullptr);

  State state() const { return m_state; }
  QVariantList lines() const;
  QString plain() const { return m_plain; }
  int currentLine() const { return m_currentLine; }
  int offset() const { return m_offset; }
  bool edited() const { return m_edited; }
  bool active() const { return m_active; }

  void setActive(bool on);
  void setTrack(const QString &key, const QString &title, const QString &artist,
                const QString &album);
  void setDuration(qint64 ms);
  void setPosition(qint64 ms);
  void clear();

  Q_INVOKABLE void retry();
  Q_INVOKABLE void setOffset(int ms);
  Q_INVOKABLE void syncLine(int index, qint64 positionMs);
  Q_INVOKABLE void setLineTime(int index, qint64 ms);
  Q_INVOKABLE void shiftFrom(int index, qint64 delta);
  Q_INVOKABLE void anchorLine(int index, qint64 ms);
  Q_INVOKABLE void editText(int index, const QString &text);
  Q_INVOKABLE void resetEdits();

signals:
  void stateChanged();
  void linesChanged();
  void currentLineChanged();
  void offsetChanged();
  void editedChanged();
  void activeChanged();

private:
  void setState(State s);
  void reset();
  void begin();
  void search();
  void fetch(const QUrl &url, int gen, bool isSearch);
  void onReply(const QString &raw, int gen, bool isSearch);
  QJsonObject pick(const QJsonArray &arr) const;
  void finish(const QJsonObject &obj);
  void storeNone();
  void apply(const QJsonObject &o);
  void fail();
  void refreshLine();
  void resolvePath();
  int readOffset() const;
  QString cachePath() const;
  QString legacyPath() const;
  QString offsetPath() const;
  QString editPath() const;
  void loadEdits();
  void saveEdits();
  void setEdited(bool on);
  void touch();
  void load();

  bool m_active = false;
  QJsonObject m_fallback;
  QTimer m_wait;
  State m_state = Idle;
  QList<Line> m_lines;
  QList<int> m_anchors;
  QString m_plain;
  QString m_synced;
  int m_currentLine = -1;
  QString m_key, m_title, m_artist, m_album;
  QString m_path;
  qint64 m_duration = 0;
  qint64 m_lastPos = 0;
  int m_offset = 0;
  bool m_pending = false;
  bool m_edited = false;
  int m_gen = 0;
};
