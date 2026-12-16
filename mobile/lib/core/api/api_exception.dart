class ApiException implements Exception {
  final int statusCode;
  final String message;
  /// Set when a manager could allow what was refused.
  final String? approvalType;
  final double approvalAmount;
  /// A stable word from the server, such as LICENSE_SUSPENDED.
  final String? code;
  ApiException(this.statusCode, this.message, {this.approvalType, this.approvalAmount = 0, this.code});

  /// True when the server didn't actually refuse the request (it's waking
  /// up, broken, rate limiting, or the token expired), so the same request
  /// can succeed later and is safe to queue.
  bool get isRetryable => statusCode >= 500 || statusCode == 401 || statusCode == 408 || statusCode == 426 || statusCode == 429;

  @override
  String toString() => message;
}
