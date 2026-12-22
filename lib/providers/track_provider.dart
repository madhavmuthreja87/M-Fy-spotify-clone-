import 'dart:developer';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/widgets.dart';
import 'package:hive/hive.dart';
import 'package:just_audio/just_audio.dart';
import 'package:dio/dio.dart';

import 'package:sf/services/audio_handler.dart';
import 'package:sf/services/audis_api.dart';
import 'package:sf/models/track_model.dart';
import 'package:sf/services/youtube_services.dart';
import 'package:sf/services/download_service.dart';

class TrackProvider extends ChangeNotifier {
  final MyAudioHandler handler;
  AudioPlayer get player => handler.player;

  TrackModel? currentSong;
  bool isPlaying = false;

  List<TrackModel> trendingSongsList = [];
  List<TrackModel> latestSongsList = [];
  List<TrackModel> _queue = [];
  List<TrackModel> get queue => _queue;

  final Box recentBox = Hive.box("recentSongs");
  final Box likedBox = Hive.box("likedSongs");
  final Box playlistBox = Hive.box("playlistBox");
  final Box mostPlayedBox = Hive.box("mostPlayedBox");
  final Box downloadedSongsBox = Hive.box('downloadedSongs');
  final Box listeningStatsBox = Hive.box('listeningStatsBox');

  Duration? _lastPosition;
  int _pendingListeningMs = 0;
  String? _trackingSongId;
  static const int _flushThresholdMs = 15000;

  final YoutubeServices _ytService = YoutubeServices();
  final DownloadService _downloadService = DownloadService();

  final Map<String, double> downloadProgress = {};
  final Map<String, CancelToken> _downloadTokens = {};
  final Set<String> downloadingSongIds = {};

  int _playToken = 0;
  bool _isHandlingCompletion = false;

  // Firestore document ID: emailPrefix__first3CharsOfUid
  String get userDocId {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null || user.email == null) {
      throw Exception('User not logged in or has no email');
    }

    return '${user.email!.split('@').first}__${user.uid.substring(0, 3)}';
  }

  // ============================================================
  // FIRESTORE DEBUG HELPER
  // ============================================================

  void _logFirestoreDebug({
    required String operation,
    required String path,
    required String status,
    Object? error,
    StackTrace? stackTrace,
  }) {
    final user = FirebaseAuth.instance.currentUser;

    log('''
========== FIRESTORE DEBUG ==========
OPERATION: $operation
STATUS: $status
PROJECT ID: ${Firebase.app().options.projectId}
AUTH UID: ${user?.uid}
AUTH EMAIL: ${user?.email}
DOCUMENT PATH: $path
ERROR: ${error ?? 'None'}
=====================================
''');

    if (stackTrace != null) {
      log('FIRESTORE STACK TRACE', stackTrace: stackTrace);
    }
  }

  // ============================================================
  // QUEUE
  // ============================================================

  void addToQueue(TrackModel song) {
    queue.add(song);
    notifyListeners();
  }

  void removeFromQueue(int idx) {
    if (idx < 0 || idx >= queue.length) return;

    queue.removeAt(idx);
    notifyListeners();
  }

  void clearQueue() {
    queue.clear();
    currentQueueIndex = -1;
    notifyListeners();
  }

  int currentQueueIndex = -1;

  Future<void> playNextInQueue() async {
    if (_queue.isEmpty) {
      log('NEXT: Queue is empty');
      return;
    }

    final int nextIndex;

    if (currentQueueIndex == -1) {
      final currentIndex = _queue.indexWhere(
        (song) => song.id == currentSong?.id,
      );

      nextIndex = currentIndex == -1 ? 0 : currentIndex + 1;
    } else {
      nextIndex = currentQueueIndex + 1;
    }

    if (nextIndex >= _queue.length) {
      log('NEXT: Already at the end of the queue');
      return;
    }

    currentQueueIndex = nextIndex;
    log('NEXT: Playing queue index $currentQueueIndex');

    await setSongAndPlay(_queue[currentQueueIndex]);
  }

  Future<void> clearLocalMusicData() async {
    await recentBox.clear();
    await likedBox.clear();
    await playlistBox.clear();
    await mostPlayedBox.clear();
    await downloadedSongsBox.clear();
    await listeningStatsBox.clear();

    homeSongsList.clear();
    trendingSongsList.clear();
    latestSongsList.clear();

    currentSong = null;
    currentQueueIndex = -1;
    _queue.clear();

    await player.stop();

    notifyListeners();

    log("ALL LOCAL MUSIC DATA CLEARED");
  }

  // ============================================================
  // AUTOPLAY
  // ============================================================

  Future<void> _handleSongCompleted() async {
    if (_isHandlingCompletion) return;

    _isHandlingCompletion = true;

    try {
      if (_queue.isNotEmpty) {
        final currentIndex = currentQueueIndex == -1
            ? _queue.indexWhere((song) => song.id == currentSong?.id)
            : currentQueueIndex;

        final nextIndex = currentIndex == -1 ? 0 : currentIndex + 1;

        if (nextIndex < _queue.length) {
          await playNextInQueue();
          return;
        }
      }

      await _playNextSongBySameArtist();
    } catch (e, stack) {
      log('AUTOPLAY ERROR: $e', stackTrace: stack);
    } finally {
      _isHandlingCompletion = false;
    }
  }

  Future<void> _playNextSongBySameArtist() async {
    final finishedSong = currentSong;

    if (finishedSong == null || finishedSong.artist.trim().isEmpty) {
      log('AUTOPLAY: No current song or artist found');
      return;
    }

    final startingToken = _playToken;

    try {
      final artist = finishedSong.artist.trim();

      log('AUTOPLAY: Searching songs by $artist');

      final videos = await _ytService.searchFromYoutube('$artist songs');

      if (_playToken != startingToken || currentSong?.id != finishedSong.id) {
        log('AUTOPLAY: Search result ignored because song changed');
        return;
      }

      final seenIds = <String>{};

      final recommendations = videos.where((video) {
        final id = video.id.value;

        if (id == finishedSong.id || !seenIds.add(id)) {
          return false;
        }

        return true;
      }).toList();

      if (recommendations.isEmpty) {
        log('AUTOPLAY: No other songs found for $artist');
        return;
      }

      final video = recommendations.first;

      final nextSong = TrackModel(
        id: video.id.value,
        title: video.title,
        artist: video.author,
        duration: video.duration?.inSeconds ?? 0,
        isStreamable: 'true',
        artwork: video.thumbnails.maxResUrl,
        streamUrl: null,
      );

      log('AUTOPLAY: Playing ${nextSong.title} by ${nextSong.artist}');

      await setSongAndPlay(nextSong);
    } catch (e, stack) {
      log('SAME ARTIST AUTOPLAY FAILED: $e', stackTrace: stack);
    }
  }

  Future<void> playPreviousInQueue() async {
    if (_queue.isEmpty) {
      log('PREVIOUS: Queue is empty');
      return;
    }

    final int previousIndex;

    if (currentQueueIndex == -1) {
      final currentIndex = _queue.indexWhere(
        (song) => song.id == currentSong?.id,
      );

      previousIndex = currentIndex == -1 ? -1 : currentIndex - 1;
    } else {
      previousIndex = currentQueueIndex - 1;
    }

    if (previousIndex < 0 || previousIndex >= _queue.length) {
      log('PREVIOUS: Already at the beginning of the queue');
      return;
    }

    currentQueueIndex = previousIndex;

    log('PREVIOUS: Playing queue index $currentQueueIndex');

    await setSongAndPlay(_queue[currentQueueIndex]);
  }

  // ============================================================
  // CONSTRUCTOR
  // ============================================================

  TrackProvider(this.handler) {
    player.positionStream.listen(_trackListeningTime);

    handler.onNext = () async {
      log('TRACK PROVIDER: onNext callback received');
      await playNextInQueue();
    };

    handler.onPrevious = () async {
      log('TRACK PROVIDER: onPrevious callback received');
      await playPreviousInQueue();
    };

    log('TRACK PROVIDER: callbacks registered');

    player.playingStream.listen((playing) {
      if (_playToken == 0) return;

      isPlaying = playing;
      notifyListeners();
    });

    player.processingStateStream.listen((state) {
      if (state == ProcessingState.completed) {
        _handleSongCompleted();
      }
    });
  }

  // ============================================================
  // LISTENING STATISTICS
  // ============================================================

  DateTime get weekStart {
    final now = DateTime.now();

    return DateTime(
      now.year,
      now.month,
      now.day,
    ).subtract(Duration(days: now.weekday - 1));
  }

  List<Map<String, dynamic>> get weeklyListeningRecords {
    final start = weekStart;

    return listeningStatsBox.values
        .map((e) => Map<String, dynamic>.from(e))
        .where((song) {
          final date = DateTime.parse(song['date']);
          return !date.isBefore(start);
        })
        .toList();
  }

  bool _isYoutubeId(String id) {
    return RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(id);
  }

  // ============================================================
  // AUDIO PLAYBACK
  // ============================================================

  Future<void> setSongAndPlay(TrackModel song) async {
    await _saveListeningTime();

    _trackingSongId = song.id;
    _lastPosition = null;

    final token = ++_playToken;

    currentSong = song;
    isPlaying = false;

    notifyListeners();

    try {
      handler.mediaItem.add(
        MediaItem(
          id: song.id.toString(),
          title: song.title,
          artist: song.artist,
          artUri: Uri.tryParse(song.artwork ?? ''),
          duration: Duration(seconds: int.tryParse('${song.duration}') ?? 0),
        ),
      );

      await saveRecentSongs(song);

      if (token != _playToken) return;

      if (_isYoutubeId(song.id)) {
        log('YT AUDIO: ${song.id} - ${song.title}');

        await _ytService.getAudioStream(song.id, player, forceRefresh: true);

        isPlaying = true;
        notifyListeners();
      } else {
        log('AUDIUS AUDIO: ${song.id}');

        final freshUrl = await AudisApi().getFreshStreamUrl(song.id);

        if (token != _playToken) return;

        await player.setUrl(freshUrl);
        await player.play();

        isPlaying = true;
        notifyListeners();
      }

      if (token != _playToken) return;

      if (player.playing) {
        await recordSongPlayedCount(song);
      }
    } catch (e, st) {
      log('PLAY ERROR: $e\n$st');

      if (token == _playToken) {
        isPlaying = false;
        currentSong = null;
        notifyListeners();
      }
    }
  }

  Future<void> pause() async {
    await handler.pause();
    _lastPosition = null;
    await _saveListeningTime();
  }

  Future<void> resume() async {
    _lastPosition = null;
    await handler.play();
  }

  Future<void> stop() async {
    await handler.stop();
    _lastPosition = null;
    await _saveListeningTime();
  }

  Future<void> removePlayer() async {
    await handler.stop();

    currentSong = null;
    isPlaying = false;

    notifyListeners();
  }

  void _trackListeningTime(Duration position) {
    if (!player.playing || currentSong == null) {
      _lastPosition = null;
      return;
    }

    final song = currentSong!;

    if (_trackingSongId != song.id) {
      _trackingSongId = song.id;
      _lastPosition = position;
      return;
    }

    final previous = _lastPosition;
    _lastPosition = position;

    if (previous == null) return;

    final difference = position.inMilliseconds - previous.inMilliseconds;

    if (difference <= 0 || difference > 2000) return;

    _pendingListeningMs += difference;

    if (_pendingListeningMs >= _flushThresholdMs) {
      _saveListeningTime();
    }
  }

  Future<void> _saveListeningTime() async {
    if (_pendingListeningMs <= 0 || currentSong == null) {
      return;
    }

    final song = currentSong!;
    final now = DateTime.now();

    final dateKey =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';

    final key = '${dateKey}_${song.id}';

    final existing = Map<String, dynamic>.from(
      listeningStatsBox.get(
        key,
        defaultValue: {
          'songId': song.id,
          'title': song.title,
          'artist': song.artist,
          'artwork': song.artwork,
          'date': dateKey,
          'listenedMs': 0,
        },
      ),
    );

    existing['listenedMs'] =
        (existing['listenedMs'] as int) + _pendingListeningMs;

    final milliseconds = _pendingListeningMs;
    _pendingListeningMs = 0;

    try {
      await listeningStatsBox.put(key, existing);
    } catch (e) {
      _pendingListeningMs += milliseconds;
      rethrow;
    }
  }

  int get weeklyListeningMinutes {
    final totalMs = weeklyListeningRecords.fold<int>(
      0,
      (sum, song) => sum + (song['listenedMs'] as int),
    );

    return totalMs ~/ 60000;
  }

  List<Map<String, dynamic>> get weeklyTopArtists {
    final Map<String, int> artists = {};

    for (final song in weeklyListeningRecords) {
      final artist = song['artist'] ?? 'Unknown Artist';

      artists[artist] = (artists[artist] ?? 0) + (song['listenedMs'] as int);
    }

    final result = artists.entries
        .map((e) => {'artist': e.key, 'minutes': e.value ~/ 60000})
        .toList();

    result.sort((a, b) => (b['minutes'] as int).compareTo(a['minutes'] as int));

    return result;
  }

  List<Map<String, dynamic>> get weeklyTopSongs {
    final Map<String, Map<String, dynamic>> songs = {};

    for (final song in weeklyListeningRecords) {
      final id = song['songId'].toString();

      if (songs.containsKey(id)) {
        songs[id]!['listenedMs'] += song['listenedMs'] as int;
      } else {
        songs[id] = Map<String, dynamic>.from(song);
      }
    }

    final result = songs.values.toList();

    result.sort(
      (a, b) => (b['listenedMs'] as int).compareTo(a['listenedMs'] as int),
    );

    return result.take(5).map((song) {
      return {...song, 'minutes': (song['listenedMs'] as int) ~/ 60000};
    }).toList();
  }

  // ============================================================
  // MIGRATE DATA SAVED UNDER users/{uid}
  // ============================================================

  Future<void> migrateUidData() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    final users = FirebaseFirestore.instance.collection('users');
    final from = users.doc(user.uid);
    final to = users.doc(userDocId);

    // Copies only what is missing. The old data is not deleted.
    Future<void> copy(String path) async {
      final snapshot = await from.collection(path).get();

      for (final doc in snapshot.docs) {
        final target = to.collection(path).doc(doc.id);

        if (!(await target.get()).exists) {
          await target.set(doc.data());
        }
      }
    }

    await copy('recents');
    await copy('liked');

    for (final name in allplaylistsName()) {
      await savePlaylistDoc(name);
      await copy('playlists/$name/songs');
    }
  }

  // ============================================================
  // RESTORE MUSIC DATA FROM FIRESTORE
  // ============================================================

  Future<void> restoreMusicDataFromCloud() async {
    try {
      final currentUser = FirebaseAuth.instance.currentUser;

      if (currentUser == null) {
        log('No authenticated user found');
        return;
      }

      log('AUTH UID: ${currentUser.uid}');
      log('CURRENT userDocId: $userDocId');
      log('FIREBASE PROJECT: ${Firebase.app().options.projectId}');

      // Runs before the local boxes are cleared below.
      await migrateUidData();

      final userRef = FirebaseFirestore.instance
          .collection('users')
          .doc(userDocId);

      final recentSnapshot = await userRef.collection('recents').get();

      final likedSnapshot = await userRef.collection('liked').get();

      log('Cloud recents count: ${recentSnapshot.docs.length}');
      log('Cloud liked count: ${likedSnapshot.docs.length}');

      await recentBox.clear();

      for (final doc in recentSnapshot.docs) {
        final data = doc.data();
        final playedAt = data['playedAt'];

        await recentBox.put(doc.id, {
          'id': data['id'] ?? doc.id,
          'title': data['title'],
          'artist': data['artist'],
          'duration': data['duration'],
          'is_streamable': data['is_streamable'],
          'artwork': data['artwork'],
          'streamUrl': data['streamUrl'],
          'playedAt': playedAt is Timestamp
              ? playedAt.millisecondsSinceEpoch
              : DateTime.now().millisecondsSinceEpoch,
        });
      }

      await likedBox.clear();

      for (final doc in likedSnapshot.docs) {
        final data = doc.data();

        await likedBox.put(doc.id, {
          'id': data['id'] ?? doc.id,
          'title': data['title'],
          'artist': data['artist'],
          'duration': data['duration'],
          'is_streamable': data['is_streamable'],
          'artwork': data['artwork'],
          'streamUrl': data['streamUrl'],
        });
      }

      notifyListeners();

      log('Recent songs restored: ${recentBox.length}');
      log('Liked songs restored: ${likedBox.length}');
    } catch (e, stackTrace) {
      log('Music data restoration failed: $e', stackTrace: stackTrace);
    }
  }

  // ============================================================
  // RECENT SONGS
  // ============================================================

  Future<void> saveRecentSongs(TrackModel song) async {
    await recentBox.delete(song.id);

    await recentBox.put(song.id, {
      'id': song.id,
      'title': song.title,
      'artist': song.artist,
      'duration': song.duration,
      'is_streamable': song.isStreamable,
      'artwork': song.artwork,
      'streamUrl': song.streamUrl,
      'playedAt': DateTime.now().millisecondsSinceEpoch,
    });

    try {
      await saveSongToCloudRecents('recents', song);

      log('CLOUD RECENTS: Song saved successfully');
    } catch (e, st) {
      log('CLOUD RECENTS ERROR', error: e, stackTrace: st);
    }
  }

  Future<void> saveSongToCloudRecents(
    String collection,
    TrackModel song,
  ) async {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      log('FIRESTORE RECENTS: User is not logged in');
      return;
    }

    final docRef = FirebaseFirestore.instance
        .collection('users')
        .doc(userDocId)
        .collection(collection)
        .doc(song.id);

    _logFirestoreDebug(
      operation: 'SAVE RECENT SONG',
      path: docRef.path,
      status: 'STARTED',
    );

    try {
      await docRef.set({
        'id': song.id,
        'title': song.title,
        'artist': song.artist,
        'duration': song.duration,
        'is_streamable': song.isStreamable,
        'artwork': song.artwork,
        'playedAt': FieldValue.serverTimestamp(),
      });

      _logFirestoreDebug(
        operation: 'SAVE RECENT SONG',
        path: docRef.path,
        status: 'SUCCESS',
      );
    } catch (e, st) {
      _logFirestoreDebug(
        operation: 'SAVE RECENT SONG',
        path: docRef.path,
        status: 'FAILED',
        error: e,
        stackTrace: st,
      );

      rethrow;
    }
  }

  Future<void> removeRecentSong(String id) async {
    await recentBox.delete(id);
    notifyListeners();
  }

  Future<void> removeAllrecentSong() async {
    await recentBox.clear();
    notifyListeners();
  }

  List<Map> recentSongs() {
    final songs = recentBox.values
        .map((s) => Map<String, dynamic>.from(s))
        .toList();

    songs.sort((a, b) => b['playedAt'].compareTo(a['playedAt']));

    return songs;
  }

  // ============================================================
  // MOST PLAYED
  // ============================================================

  Future<void> recordSongPlayedCount(TrackModel song) async {
    final existing = mostPlayedBox.get(song.id);

    final currentCount = existing == null
        ? 0
        : (existing['playCount'] as int? ?? 0);

    await mostPlayedBox.put(song.id, {
      'id': song.id,
      'title': song.title,
      'artist': song.artist,
      'duration': song.duration,
      'is_streamable': song.isStreamable,
      'artwork': song.artwork,
      'streamUrl': song.streamUrl,
      'playCount': currentCount + 1,
    });

    notifyListeners();
  }

  List<Map> mostPlayedSong() {
    final songs = mostPlayedBox.values
        .map((s) => Map<String, dynamic>.from(s))
        .toList();

    songs.sort(
      (a, b) => (b['playCount'] as int).compareTo(a['playCount'] as int),
    );

    return songs.take(7).toList();
  }

  // ============================================================
  // LIKED SONGS
  // ============================================================

  Future<void> saveLikedSongs(TrackModel song) async {
    await likedBox.put(song.id, {
      'id': song.id,
      'title': song.title,
      'artist': song.artist,
      'duration': song.duration,
      'is_streamable': song.isStreamable,
      'artwork': song.artwork,
      'streamUrl': song.streamUrl,
    });

    // Update the UI first, so a slow network does not delay it.
    notifyListeners();

    await saveSongToCloudLiked('liked', song);
  }

  Future<void> saveSongToCloudLiked(String collection, TrackModel song) async {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      log('FIRESTORE LIKED: User is not logged in');
      return;
    }

    final docRef = FirebaseFirestore.instance
        .collection('users')
        .doc(userDocId)
        .collection(collection)
        .doc(song.id);

    _logFirestoreDebug(
      operation: 'SAVE LIKED SONG',
      path: docRef.path,
      status: 'STARTED',
    );

    try {
      await docRef.set({
        'id': song.id,
        'title': song.title,
        'artist': song.artist,
        'duration': song.duration,
        'is_streamable': song.isStreamable,
        'artwork': song.artwork,
        'playedAt': FieldValue.serverTimestamp(),
      });

      _logFirestoreDebug(
        operation: 'SAVE LIKED SONG',
        path: docRef.path,
        status: 'SUCCESS',
      );
    } catch (e, st) {
      _logFirestoreDebug(
        operation: 'SAVE LIKED SONG',
        path: docRef.path,
        status: 'FAILED',
        error: e,
        stackTrace: st,
      );

      rethrow;
    }
  }

  List<Map> likedSongs() {
    return likedBox.values.map((s) => Map<String, dynamic>.from(s)).toList();
  }

  Future<void> removeLikedSong(String id) async {
    await likedBox.delete(id);
    notifyListeners();
  }

  // ============================================================
  // PLAYLISTS
  // ============================================================

  Future<void> savePlaylistDoc(String pname) async {
    if (FirebaseAuth.instance.currentUser == null) return;

    await FirebaseFirestore.instance
        .collection('users')
        .doc(userDocId)
        .collection('playlists')
        .doc(pname)
        .set({'name': pname}, SetOptions(merge: true));
  }

  Future<void> createPlaylist(String pname) async {
    await playlistBox.put(pname, []);
    notifyListeners();

    await savePlaylistDoc(pname);
  }

  Future<void> removePlaylist(String pname) async {
    await playlistBox.delete(pname);
    notifyListeners();
  }

  Future<void> addToPlaylist(String pname, TrackModel tm) async {
    final existing = List<Map>.from(
      playlistBox.get(pname, defaultValue: <Map>[]),
    );

    existing.add({
      'id': tm.id,
      'title': tm.title,
      'artist': tm.artist,
      'duration': tm.duration,
      'is_streamable': tm.isStreamable,
      'artwork': tm.artwork,
      'streamUrl': tm.streamUrl,
    });

    await playlistBox.put(pname, existing);
    notifyListeners();

    await savePlaylistDoc(pname);
    await saveSongToCloudPlaylist('playlists', pname, tm);
  }

  Future<void> saveSongToCloudPlaylist(
    String collection,
    String pname,
    TrackModel song,
  ) async {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      log('FIRESTORE PLAYLIST: User is not logged in');
      return;
    }

    final docRef = FirebaseFirestore.instance
        .collection('users')
        .doc(userDocId)
        .collection(collection)
        .doc(pname)
        .collection('songs')
        .doc(song.id);

    _logFirestoreDebug(
      operation: 'SAVE PLAYLIST SONG',
      path: docRef.path,
      status: 'STARTED',
    );

    try {
      await docRef.set({
        'id': song.id,
        'title': song.title,
        'artist': song.artist,
        'duration': song.duration,
        'is_streamable': song.isStreamable,
        'artwork': song.artwork,
        'playedAt': FieldValue.serverTimestamp(),
      });

      _logFirestoreDebug(
        operation: 'SAVE PLAYLIST SONG',
        path: docRef.path,
        status: 'SUCCESS',
      );
    } catch (e, st) {
      _logFirestoreDebug(
        operation: 'SAVE PLAYLIST SONG',
        path: docRef.path,
        status: 'FAILED',
        error: e,
        stackTrace: st,
      );

      rethrow;
    }
  }

  Future<void> removeFromPlaylist(String pname, String songID) async {
    final existing = List<Map>.from(
      playlistBox.get(pname, defaultValue: <Map>[]),
    );

    existing.removeWhere((s) => s['id'] == songID);

    await playlistBox.put(pname, existing);

    notifyListeners();
  }

  List<String> allplaylistsName() {
    return playlistBox.keys.cast<String>().toList();
  }

  List<Map> songsOfPlaylist(String pname) {
    return List<Map>.from(playlistBox.get(pname, defaultValue: <Map>[]));
  }

  // ============================================================
  // HOME SONGS
  // ============================================================

  List<TrackModel> homeSongsList = [];

  Future<void> fetchTrendingSongs() async {
    try {
      trendingSongsList = await AudisApi().getTrendingTracks();
      notifyListeners();
    } catch (e) {
      log("Error fetching trending: $e");
    }
  }

  List<TrackModel> trendingSongs() => trendingSongsList;

  Future<void> fetchLatestSongs() async {
    try {
      latestSongsList = await AudisApi().getLatestTracks();
      notifyListeners();
    } catch (e) {
      log("Error fetching latest: $e");
    }
  }

  List<TrackModel> LatestSongs() => latestSongsList;

  Future<void> fetchInitialHomeSongs({
    required List<String> selectedArtists,
    required String selectedLanguages,
  }) async {
    log('INITIAL HOME RECOMMENDATIONS STARTED');
    log('Artists: $selectedArtists');
    log('Language: $selectedLanguages');

    if (mostPlayedBox.length >= 7) {
      log('Using most played songs');
      notifyListeners();
      return;
    }

    final Map<String, TrackModel> uniqueSongs = {};

    try {
      for (final artist in selectedArtists.take(3)) {
        try {
          log('Searching songs for: $artist');

          final videos = await _ytService.searchFromYoutube(
            '$artist popular songs',
          );

          for (final video in videos.take(2)) {
            uniqueSongs.putIfAbsent(
              video.id.value,
              () => TrackModel(
                id: video.id.value,
                title: video.title,
                artist: video.author,
                duration: video.duration?.inSeconds ?? 0,
                isStreamable: 'true',
                artwork: video.thumbnails.maxResUrl,
                streamUrl: null,
              ),
            );
          }
        } catch (e) {
          log('Failed to fetch songs for $artist: $e');
          continue;
        }
      }

      if (selectedLanguages.isNotEmpty) {
        try {
          log('Searching language: $selectedLanguages');

          final videos = await _ytService.searchFromYoutube(
            '$selectedLanguages popular songs',
          );

          for (final video in videos) {
            if (!uniqueSongs.containsKey(video.id.value)) {
              uniqueSongs[video.id.value] = TrackModel(
                id: video.id.value,
                title: video.title,
                artist: video.author,
                duration: video.duration?.inSeconds ?? 0,
                isStreamable: 'true',
                artwork: video.thumbnails.maxResUrl,
                streamUrl: null,
              );

              break;
            }
          }
        } catch (e) {
          log('Language search failed: $e');
        }
      }

      if (uniqueSongs.isNotEmpty) {
        homeSongsList = uniqueSongs.values.take(7).toList();
        notifyListeners();
      }

      log('INITIAL HOME SONG COUNT: ${homeSongsList.length}');
      log('INITIAL HOME SONGS: ${homeSongsList.map((e) => e.title).toList()}');
    } catch (e, stack) {
      log('INITIAL HOME ERROR: $e', stackTrace: stack);
    }
  }

  // ============================================================
  // DOWNLOADS
  // ============================================================

  Future<bool> isDownloaded(String songId) async {
    final box = await downloadedSongsBox;
    final data = box.get(songId);

    if (data is! Map) return false;

    final path = data['localPath'];

    if (path is! String || path.isEmpty) return false;

    return File(path).exists();
  }

  Future<List<Map<String, dynamic>>> getDownloadedSongs() async {
    final box = await downloadedSongsBox;
    final result = <Map<String, dynamic>>[];

    for (final key in box.keys.toList()) {
      final data = box.get(key);

      if (data is! Map) continue;

      final song = Map<String, dynamic>.from(data);
      final path = song['localPath'];

      if (path is String && await File(path).exists()) {
        result.add(song);
      } else {
        await box.delete(key);
      }
    }

    return result;
  }

  Future<void> downloadSong(TrackModel track) async {
    final id = track.id;

    if (downloadingSongIds.contains(id)) {
      log('Download already in progress: $id');
      return;
    }

    if (await isDownloaded(id)) {
      log('Song already downloaded: ${track.title}');
      return;
    }

    final cancelToken = CancelToken();

    downloadingSongIds.add(id);
    _downloadTokens[id] = cancelToken;
    downloadProgress[id] = 0.0;

    notifyListeners();

    try {
      String url;

      if (_isYoutubeId(id)) {
        final uri = await _ytService.resolveAudioUri(id, forceRefresh: true);

        url = uri.toString();

        log('YT DOWNLOAD: resolved audio URL for ${track.title}');
      } else {
        url = track.streamUrl?.trim() ?? '';

        if (url.isEmpty) {
          throw Exception('No download URL available for ${track.title}.');
        }
      }

      final safeId = id.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');

      double lastNotifiedProgress = -1.0;

      final localPath = await _downloadService.downloadAudio(
        url: url,
        fileName: '$safeId.audio',
        cancelToken: cancelToken,
        onProgress: (progress) {
          final normalized = progress.clamp(0.0, 1.0).toDouble();

          if (lastNotifiedProgress < 0 ||
              normalized - lastNotifiedProgress >= 0.01 ||
              normalized >= 1.0) {
            lastNotifiedProgress = normalized;
            downloadProgress[id] = normalized;
            notifyListeners();
          }
        },
      );

      final file = File(localPath);

      if (!await file.exists() || await file.length() == 0) {
        throw Exception('Downloaded file is missing or empty.');
      }

      await downloadedSongsBox.put(id, {
        'id': track.id,
        'title': track.title,
        'artist': track.artist,
        'duration': track.duration,
        'artwork': track.artwork ?? '',
        'source': _isYoutubeId(id) ? 'youtube' : 'audius',
        'localPath': localPath,
      });

      await downloadedSongsBox.flush();

      log('DOWNLOAD SUCCESS: ${track.title}');
      log('Saved path: $localPath');
    } catch (e, stackTrace) {
      log('DOWNLOAD FAILED: ${track.title}', error: e, stackTrace: stackTrace);

      rethrow;
    } finally {
      downloadingSongIds.remove(id);
      _downloadTokens.remove(id);
      downloadProgress.remove(id);

      notifyListeners();
    }
  }

  void cancelDownload(String songId) {
    _downloadTokens[songId]?.cancel('Download cancelled');
  }

  Future<void> removeDownload(String songId) async {
    final box = await downloadedSongsBox;
    final data = box.get(songId);

    if (data is Map && data['localPath'] is String) {
      await _downloadService.deleteAudio(data['localPath'] as String);
    }

    await box.delete(songId);

    notifyListeners();
  }

  Future<void> playDownloadedSong(TrackModel song, String localPath) async {
    final file = File(localPath);

    if (!await file.exists() || await file.length() == 0) {
      throw Exception('Downloaded audio file is missing or empty.');
    }

    final token = ++_playToken;

    currentSong = song;
    isPlaying = false;

    notifyListeners();

    try {
      handler.mediaItem.add(
        MediaItem(
          id: song.id,
          title: song.title,
          artist: song.artist,
          artUri: Uri.tryParse(song.artwork ?? ''),
          duration: Duration(seconds: int.tryParse('${song.duration}') ?? 0),
        ),
      );

      await saveRecentSongs(song);

      if (token != _playToken) return;

      await player.setAudioSource(AudioSource.file(localPath));

      if (token != _playToken) return;

      await player.play();

      isPlaying = player.playing;

      notifyListeners();

      if (player.playing) {
        await recordSongPlayedCount(song);
      }
    } catch (e, stack) {
      log('Downloaded playback failed: $e', stackTrace: stack);

      if (token == _playToken) {
        isPlaying = false;
        notifyListeners();
      }

      rethrow;
    }
  }

  @override
  void dispose() {
    super.dispose();
  }
}
