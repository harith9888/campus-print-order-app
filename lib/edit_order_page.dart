import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

class EditOrderPage extends StatefulWidget {
  const EditOrderPage({
    super.key,
    required this.order,
    required this.adminPin,
  });

  final Map<String, dynamic> order;
  final String adminPin;

  @override
  State<EditOrderPage> createState() => _EditOrderPageState();
}

class _EditOrderPageState extends State<EditOrderPage> {
  static const _timeout = Duration(seconds: 8);
  final _formKey = GlobalKey<FormState>();
  late final _document = TextEditingController(
    text: widget.order['document_name'] as String,
  );
  late final _pages = TextEditingController(
    text: widget.order['pages'].toString(),
  );
  late final _copies = TextEditingController(
    text: widget.order['copies'].toString(),
  );

  bool _saving = false;
  String? _error;

  Future<void> updateOrder() async {
    if (_saving || !_formKey.currentState!.validate()) return;

    setState(() {
      _saving = true;
      _error = null;
    });

    final client = HttpClient()..connectionTimeout = _timeout;
    try {
      final id = widget.order['id'];
      final data = utf8.encode(jsonEncode({
        'document_name': _document.text.trim(),
        'pages': int.parse(_pages.text.trim(), radix: 10),
        'copies': int.parse(_copies.text.trim(), radix: 10),
      }));
      final request = await client
          .putUrl(Uri.parse('http://10.0.2.2:8765/orders/$id'))
          .timeout(_timeout);
      request.headers.set('X-Admin-Pin', widget.adminPin);
      request.headers.contentType = ContentType.json;
      request.contentLength = data.length;
      request.add(data);

      final response = await request.close().timeout(_timeout);
      final body = await response.transform(utf8.decoder).join().timeout(
        _timeout,
      );
      if (!mounted) return;
      if (response.statusCode == HttpStatus.ok) {
        final result = jsonDecode(body) as Map<String, dynamic>;
        Navigator.of(context).pop(result['order'] as Map<String, dynamic>);
        return;
      }

      setState(() {
        _error = switch (response.statusCode) {
          HttpStatus.forbidden => 'Go back, refresh, and enter the current PIN.',
          HttpStatus.notFound => 'This order is no longer available.',
          _ => 'Could not update the order. Please try again.',
        };
      });
    } on Exception {
      if (mounted) {
        setState(() => _error = 'Could not contact the order service.');
      }
    } finally {
      client.close(force: true);
      if (mounted) {
        setState(() => _saving = false);
      }
    }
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
    _document.dispose();
    _pages.dispose();
    _copies.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Edit Order #${widget.order['id']}')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text('Student: ${widget.order['username']}'),
            const SizedBox(height: 16),
            TextFormField(
              controller: _document,
              enabled: !_saving,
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
            numberField('Number of Pages', _pages),
            const SizedBox(height: 16),
            numberField('Number of Copies', _copies),
            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: _saving ? null : updateOrder,
              child: Text(_saving ? 'Saving...' : 'Update Order'),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
