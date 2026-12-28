/// Keep each operation and its cache update together across FileHelper instances.
/// Callers still receive their own errors, but a failed operation never blocks
/// the next one.
class FileQueue {
  Future<void> _tail = Future.value();

  Future<T> run<T>(Future<T> Function() operation) {
    final result = _tail.then((_) => operation());
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
}
