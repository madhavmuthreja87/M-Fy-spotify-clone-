import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:hive/hive.dart';

class SignUpProvider extends ChangeNotifier {
  String name = '';
  String email = '';
  String username = '';
  String pic = '';
  String gender = '';

  DateTime? dob;

  List<String> languages = [];
  List<String> artists = [];
  List<String> genres = [];

  final Box artistsBox = Hive.box("artistsBox");

  // Custom Firestore document ID
  String getUserDocId(User user) {
    if (user.email == null || user.uid.length < 3) {
      throw Exception('Invalid user details');
    }

    return '${user.email!.split('@').first}__${user.uid.substring(0, 3)}';
  }

  // SAVE PROFILE TO FIRESTORE
  Future<void> saveProfileToCloud() async {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      throw Exception('User not logged in');
    }

    try {
      final userDocId = getUserDocId(user);

      await FirebaseFirestore.instance.collection('users').doc(userDocId).set({
        'uid': user.uid,
        'name': name,
        'email': user.email,
        'username': username,
        'pic': pic,
        'gender': gender,
        'dob': dob?.toIso8601String(),
        'languages': languages,
        'artists': artists,
        'genres': genres,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      print('PROFILE SAVED SUCCESSFULLY');
    } on FirebaseException catch (e) {
      print('FIRESTORE ERROR: ${e.code}');
      print('MESSAGE: ${e.message}');
      rethrow;
    }
  }

  // RESTORE PROFILE FROM FIRESTORE
  Future<void> restoreProfileFromCloud() async {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      throw Exception('User not logged in');
    }

    try {
      final userDocId = getUserDocId(user);

      final snapshot = await FirebaseFirestore.instance
          .collection('users')
          .doc(userDocId)
          .get();

      if (!snapshot.exists) {
        throw Exception('User document not found');
      }

      final data = snapshot.data()!;

      if (data['uid'] != user.uid) {
        throw Exception('Profile ownership mismatch');
      }

      name = data['name'] ?? '';
      email = data['email'] ?? '';
      username = data['username'] ?? '';
      pic = data['pic'] ?? '';
      gender = data['gender'] ?? '';

      final dobValue = data['dob'];

      if (dobValue is Timestamp) {
        dob = dobValue.toDate();
      } else if (dobValue is String) {
        dob = DateTime.tryParse(dobValue);
      } else {
        dob = null;
      }

      languages = List<String>.from(data['languages'] ?? []);
      artists = List<String>.from(data['artists'] ?? []);
      genres = List<String>.from(data['genres'] ?? []);

      await artistsBox.clear();

      for (final artist in artists) {
        await artistsBox.put(artist, {'name': artist});
      }

      notifyListeners();

      print('PROFILE RESTORED SUCCESSFULLY');
    } on FirebaseException catch (e) {
      print('FIRESTORE ERROR: ${e.code}');
      print('MESSAGE: ${e.message}');
      rethrow;
    }
  }

  void setName(String value) {
    name = value;
    notifyListeners();
  }

  void setEmail(String value) {
    email = value;
    notifyListeners();
  }

  void setUsetname(String value) {
    username = value;
    notifyListeners();
  }

  void setPic(String value) {
    pic = value;
    notifyListeners();
  }

  void setGender(String value) {
    gender = value;
    notifyListeners();
  }

  void setDOB(DateTime date) {
    dob = date;
    notifyListeners();
  }

  void setLanguages(List<String> value) {
    languages = value;
    notifyListeners();
  }

  Future<void> setArtists(List<String> value) async {
    artists = value;

    for (final artist in value) {
      await artistsBox.put(artist, {'name': artist});
    }

    notifyListeners();
  }

  List<Map> artistsList() =>
      artistsBox.values.map((a) => Map<String, dynamic>.from(a)).toList();

  void setGenres(List<String> value) {
    genres = value;
    notifyListeners();
  }

  Future<void> clearUserProfile() async {
    name = '';
    email = '';
    username = '';
    pic = '';
    gender = '';
    dob = null;

    languages = [];
    artists = [];
    genres = [];

    await artistsBox.clear();
    notifyListeners();
  }
}
