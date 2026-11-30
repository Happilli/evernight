#pragma once
#include <QList>
#include <QObject>
#include <QString>
#include <QTimer>
#include <QUrl>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

class QJsonObject;

class LyricsEngine : public QObject {
  Q_OBJECT
  QML_ELEMENT
  QML_UNCREATABLE("owned by Controller")
  Q_PROPERTY(State state READ state NOTIFY stateChanged)
  Q_PROPERTY(QVariantList lines READ lines NOTIFY linesChanged)
  Q_PROPERTY(QString plain READ plain NOTIFY linesChanged)
  Q_PROPERTY(int currentLine READ currentLine NOTIFY currentLineChanged)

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

  void setTrack(const QString &key, const QString &title, const QString &artist,
                const QString &album);
  void setDuration(qint64 ms);
  void setPosition(qint64 ms);
  void clear();

  Q_INVOKABLE void retry();

signals:
  void stateChanged();
  void linesChanged();
  void currentLineChanged();

private:
  void setState(State s);
  void reset();
  void begin();
  void search();
  void fetch(const QUrl &url, int gen, bool isSearch);
  void onReply(const QString &raw, int gen, bool isSearch);
  void finish(const QJsonObject &obj);
  void storeNone();
  void apply(const QJsonObject &o);
  void fail();
  QString cachePath() const;

  QTimer m_wait;
  State m_state = Idle;
  QList<Line> m_lines;
  QString m_plain;
  int m_currentLine = -1;
  QString m_key, m_title, m_artist, m_album;
  qint64 m_duration = 0;
  bool m_pending = false;
  int m_gen = 0;
};
