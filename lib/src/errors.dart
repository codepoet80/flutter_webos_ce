/// A problem the person building the app can act on.
class BuildError implements Exception {
  BuildError(this.message);

  final String message;

  @override
  String toString() => message;
}
