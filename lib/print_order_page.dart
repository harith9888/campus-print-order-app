import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class PrintOrderPage extends StatefulWidget {
  const PrintOrderPage({super.key, required this.username});

  final String username;

  @override
  State<PrintOrderPage> createState() => _PrintOrderPageState();
}

class _PrintOrderPageState extends State<PrintOrderPage> {
  static const _pricePerPageBaisa = 50;
  static const _networkTimeout = Duration(seconds: 8);

  final _formKey = GlobalKey<FormState>();
  final _documentController = TextEditingController();
  final _pagesController = TextEditingController();
  final _copiesController = TextEditingController();

  int? _totalBaisa;
  String? _requestId;
  bool _saving = false;

  int get _pages => int.parse(_pagesController.text.trim(), radix: 10);
  int get _copies => int.parse(_copiesController.text.trim(), radix: 10);

  String formatOmanRials(int baisa) => (baisa / 1000).toStringAsFixed(3);

  void calculate() {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _totalBaisa = _pages * _copies * _pricePerPageBaisa;
    });
  }

  void reset() {
    _formKey.currentState!.reset();
    _documentController.clear();
    _pagesController.clear();
    _copiesController.clear();
    setState(() {
      _totalBaisa = null;
      _requestId = null;
    });
  }

  Future<void> submitOrder() async {
    if (_saving || !_formKey.currentState!.validate()) return;

    final random = Random.secure();
    final requestId = _requestId ??= base64UrlEncode(
      List<int>.generate(16, (_) => random.nextInt(256)),
    );
    final order = {
      'request_id': requestId,
      'username': widget.username,
      'document_name': _documentController.text.trim(),
      'pages': _pages,
      'copies': _copies,
    };

    setState(() => _saving = true);
    final client = HttpClient()..connectionTimeout = _networkTimeout;
    try {
      final request = await client
          .postUrl(Uri.parse('http://10.0.2.2:8765/orders'))
          .timeout(_networkTimeout);
      final bodyBytes = utf8.encode(jsonEncode(order));
      request.headers.contentType = ContentType.json;
      request.contentLength = bodyBytes.length;
      request.add(bodyBytes);

      final response = await request.close().timeout(_networkTimeout);
      final body = await response.transform(utf8.decoder).join().timeout(
        _networkTimeout,
      );
      if (!mounted) return;
      if (response.statusCode == 200 || response.statusCode == 201) {
        final savedOrder = jsonDecode(body) as Map<String, dynamic>;
        final id = savedOrder['id'] as int;
        final total = formatOmanRials(savedOrder['total_baisa'] as int);
        reset();
        showMessage('Order #$id saved. Total: $total OMR');
      } else {
        showMessage('Could not save the order. Please try again.');
      }
    } on Exception {
      if (!mounted) return;
      showMessage('Could not contact the order service. Please try again.');
    } finally {
      client.close(force: true);
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  void showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Widget numberField(String label, TextEditingController controller) {
    return TextFormField(
      controller: controller,
      enabled: !_saving,
      keyboardType: TextInputType.number,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      onChanged: (_) {
        _requestId = null;
        if (_totalBaisa != null) {
          setState(() => _totalBaisa = null);
        }
      },
      validator: (value) {
        final number = int.tryParse(value?.trim() ?? '', radix: 10);
        if (number == null || number < 1 || number > 9999) {
          return 'Enter a whole number from 1 to 9999.';
        }
        return null;
      },
    );
  }

  @override
  void dispose() {
    _documentController.dispose();
    _pagesController.dispose();
    _copiesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final total = _totalBaisa;
    return Scaffold(
      appBar: AppBar(title: const Text('New Print Order')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const Text('Price per page: 0.050 OMR'),
            const SizedBox(height: 16),
            TextFormField(
              controller: _documentController,
              enabled: !_saving,
              onChanged: (_) => _requestId = null,
              decoration: const InputDecoration(
                labelText: 'Document Name',
                border: OutlineInputBorder(),
              ),
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return 'Enter the document name.';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            numberField('Number of Pages', _pagesController),
            const SizedBox(height: 16),
            numberField('Number of Copies', _copiesController),
            const SizedBox(height: 20),
            OutlinedButton(
              onPressed: _saving ? null : calculate,
              child: const Text('Calculate'),
            ),
            if (total != null)
              Text(
                'Total: ${formatOmanRials(total)} OMR',
                style: const TextStyle(fontSize: 22),
              ),
            ElevatedButton(
              onPressed: _saving ? null : submitOrder,
              child: Text(_saving ? 'Saving...' : 'Submit Order'),
            ),
            TextButton(
              onPressed: _saving ? null : reset,
              child: const Text('Reset'),
            ),
            TextButton(
              onPressed: _saving ? null : SystemNavigator.pop,
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
  }
}
