import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const apiBase = String.fromEnvironment('API_BASE', defaultValue: 'http://10.0.2.2:8000');

final prefsProvider = Provider<SharedPreferences>((_) => throw UnimplementedError('overridden in main'));

class AuthState {
  final String? token;
  const AuthState(this.token);
  bool get signedIn => token != null;
}

class AuthNotifier extends Notifier<AuthState> {
  @override
  AuthState build() => AuthState(ref.read(prefsProvider).getString('token'));

  Future<void> setToken(String? t) async {
    final p = ref.read(prefsProvider);
    t == null ? await p.remove('token') : await p.setString('token', t);
    state = AuthState(t);
  }
}

final authProvider = NotifierProvider<AuthNotifier, AuthState>(AuthNotifier.new);

class ApiException implements Exception {
  final int? status;
  final String message;
  ApiException(this.message, [this.status]);
  @override
  String toString() => message;
}

class Api {
  final Dio _dio;
  final Ref _ref;
  Api(this._ref)
      : _dio = Dio(BaseOptions(
          baseUrl: apiBase,
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 20),
        ));

  Future<T> _run<T>(Future<Response> Function(Options o) call) async {
    final token = _ref.read(authProvider).token;
    try {
      final r = await call(Options(headers: {if (token != null) 'Authorization': 'Bearer $token'}));
      return r.data as T;
    } on DioException catch (e) {
      if (e.response?.statusCode == 401 && token != null) {
        await _ref.read(authProvider.notifier).setToken(null);
      }
      final d = e.response?.data;
      final detail = d is Map && d['detail'] != null ? d['detail'].toString() : null;
      throw ApiException(
        detail ?? (e.type == DioExceptionType.connectionError ? 'Can\'t reach the server. Check your connection.' : 'Something went wrong'),
        e.response?.statusCode,
      );
    }
  }

  Future<dynamic> get(String path, {Map<String, dynamic>? q}) =>
      _run<dynamic>((o) => _dio.get(path, queryParameters: q, options: o));
  Future<dynamic> post(String path, [Object? body]) => _run<dynamic>((o) => _dio.post(path, data: body, options: o));
  Future<dynamic> patch(String path, Object body) => _run<dynamic>((o) => _dio.patch(path, data: body, options: o));
  Future<dynamic> put(String path, Object body) => _run<dynamic>((o) => _dio.put(path, data: body, options: o));
  /// Multipart upload (photos, videos, selfies). [fields] are extra form fields such as `purpose`.
  Future<dynamic> upload(String path, List<int> bytes, String filename, {Map<String, String> fields = const {}}) =>
      _run<dynamic>((o) => _dio.post(
            path,
            data: FormData.fromMap({...fields, 'file': MultipartFile.fromBytes(bytes, filename: filename)}),
            options: o,
          ));
  Future<dynamic> delete(String path) => _run<dynamic>((o) => _dio.delete(path, options: o));
}

final apiProvider = Provider<Api>((ref) => Api(ref));

final meProvider = FutureProvider.autoDispose<Map<String, dynamic>>((ref) async {
  ref.watch(authProvider);
  return Map<String, dynamic>.from(await ref.read(apiProvider).get('/me'));
});

/// Media URLs come back from the API as server-relative signed links (or absolute S3 links).
String mediaUrl(String? u) => u == null ? '' : (u.startsWith('http') ? u : '$apiBase$u');
