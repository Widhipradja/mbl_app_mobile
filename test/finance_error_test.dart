import 'package:baraka_funds/screens/finance/finance_data.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

DioException _fail(int status, dynamic body) {
  final req = RequestOptions(path: '/api/m/v1/finance/transactions');
  return DioException(
      requestOptions: req,
      response: Response(requestOptions: req, statusCode: status, data: body));
}

void main() {
  group('400 shows why the server refused', () {
    test('the server text is part of the message', () {
      expect(financeError(_fail(400, {'error': 'invalid request: account not found'})),
          'Data ditolak server: invalid request: account not found');
    });

    test('no text from the server: the generic line', () {
      expect(financeError(_fail(400, <String, dynamic>{})),
          'Data ditolak server. Periksa isian Anda.');
      expect(financeError(_fail(400, 'not json')),
          'Data ditolak server. Periksa isian Anda.');
    });

    test('the reject-without-reason case keeps its own line', () {
      expect(
          financeError(_fail(400, {'error': 'invalid request: a reason is required to reject'})),
          'Alasan penolakan wajib diisi.');
    });
  });
}
