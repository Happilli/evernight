#pragma once

#include "DiscordPresence.h"
#include "LyricsEngine.h"
#include "MediaInfo.h"
#include "Player.h"
#include <QList>
#include <QObject>
#include <QStringList>
#include <QTimer>
#include <QUrl>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

class Controller : public QObject {
  Q_OBJECT
  QML_ELEMENT
  QML_SINGLETON
  Q_PROPERTY(Player *player READ player CONSTANT)
  Q_PROPERTY(MediaInfo *info READ info CONSTANT)
  Q_PROPERTY(DiscordPresence *discord READ discord CONSTANT)
  Q_PROPERTY(QVariantList tracks READ tracks NOTIFY tracksChanged)
  Q_PROPERTY(QVariantList albums READ albums NOTIFY tracksChanged)
  Q_PROPERTY(QVariantList artists READ artists NOTIFY tracksChanged)
  Q_PROPERTY(int current READ current NOTIFY currentChanged)
  Q_PROPERTY(int nextIndex READ nextIndex NOTIFY neighborsChanged)
  Q_PROPERTY(int prevIndex READ prevIndex NOTIFY neighborsChanged)
  Q_PROPERTY(bool playing READ playing NOTIFY playingChanged)
  Q_PROPERTY(bool shuffle READ shuffle WRITE setShuffle NOTIFY shuffleChanged)
  Q_PROPERTY(int repeatMode READ repeatMode WRITE setRepeatMode NOTIFY
                 repeatModeChanged)
  Q_PROPERTY(
      bool autoNext READ autoNext WRITE setAutoNext NOTIFY autoNextChanged)
  Q_PROPERTY(QVariantList recent READ recent NOTIFY recentChanged)
  Q_PROPERTY(QVariantList queue READ queue NOTIFY queueChanged)
  Q_PROPERTY(int sleepRemaining READ sleepRemaining NOTIFY sleepChanged)
  Q_PROPERTY(LyricsEngine *lyrics READ lyrics CONSTANT)
  Q_PROPERTY(QString currentUri READ currentUri NOTIFY currentChanged)

public:
  explicit Controller(QObject *parent = nullptr);

  Player *player() { return &m_player; }
  MediaInfo *info() { return &m_info; }
  DiscordPresence *discord() { return &m_discord; }
  LyricsEngine *lyrics() { return &m_lyrics; }
  QVariantList tracks() const;
  QVariantList albums() const;
  QVariantList artists() const;
  QVariantList recent() const;
  QVariantList queue() const;
  int current() const { return m_current; }
  bool playing() const {
    return m_switching || m_player.state() == QMediaPlayer::PlayingState;
  }
  bool shuffle() const { return m_shuffle; }
  int repeatMode() const { return m_repeatMode; }
  bool autoNext() const { return m_autoNext; }
  int sleepRemaining() const;
  void setShuffle(bool value);
  void setRepeatMode(int value);
  void setAutoNext(bool value);
  int nextIndex();
  int prevIndex();
  QString currentUri() const {
    return m_current >= 0 && m_current < m_tracks.size()
               ? m_tracks[m_current].url.toString()
               : QString();
  }

  Q_INVOKABLE void playFromQueue(int pos);
  Q_INVOKABLE void playAt(int index);
  Q_INVOKABLE void playQueue(const QStringList &uris, int start);
  Q_INVOKABLE void toggle();
  Q_INVOKABLE void next();
  Q_INVOKABLE void prev();
  Q_INVOKABLE void scanLibrary();
  Q_INVOKABLE void skipPrev();
  Q_INVOKABLE QVariantList search(const QString &query);
  Q_INVOKABLE void inspect(const QString &uri);
  Q_INVOKABLE void setSleepTimer(int seconds);

signals:
  void queueChanged();
  void inspected(const QString &uri, const QVariantList &rows);
  void tracksChanged();
  void recentChanged();
  void currentChanged();
  void playingChanged();
  void shuffleChanged();
  void repeatModeChanged();
  void autoNextChanged();
  void neighborsChanged();
  void sleepChanged();

private:
  int m_playSerial = 0;
  struct Norm {
    QStringList title, artist;
    QString titleFull;
  };
  QList<Norm> m_norm;
  bool m_normDirty = true;

  struct Track {
    QUrl url;
    QString title;
    QString artist;
    QString thumb;
    QString album;
  };

  void importLibrary();
  void loadCache();
  void saveCache() const;
  void restoreState();
  void saveState(bool fromStart = false);
  void play(int index);
  void syncDiscord();
  int queueSize() const;
  int queueAt(int pos) const;
  int queuePos() const;
  void onEnded();
  void onSleepTick();
  QVariantList group(bool byAlbum) const;

  Player m_player;
  MediaInfo m_info;
  DiscordPresence m_discord;
  LyricsEngine m_lyrics;
  QList<Track> m_tracks;
  QStringList m_recent;
  bool m_switching = false;
  QList<int> m_queue;
  int m_current = -1;
  mutable QVariantList m_tracksCache;
  mutable bool m_tracksDirty = true;
  bool m_shuffle = false;
  int m_repeatMode = 0;
  bool m_autoNext = true;
  bool m_awaitingPermission = false;
  bool m_scanning = false;
  qint64 m_pendingSeek = -1;
  qint64 m_savedPos = 0;
  QTimer m_sleepTimer;
  int m_shufflePos = -1;
  qint64 m_sleepEnd = 0;
  qint64 m_sleepFadeMs = 0;
  float m_sleepBaseVol = 1.0f;
  int m_sleepLastSec = -1;
};
