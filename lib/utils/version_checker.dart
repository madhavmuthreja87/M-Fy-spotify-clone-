class VersionChecker {
  static bool isUpdateAvailable(String current, String latest) {
    final a = current.split('.').map(int.parse).toList();
    final b = latest.split('.').map(int.parse).toList();

    for (int i = 0; i < (a.length > b.length ? a.length : b.length); i++) {
      final x = i < a.length ? a[i] : 0;
      final y = i < b.length ? b[i] : 0;

      if (x != y) return x < y;
    }

    return false;
  }
}
