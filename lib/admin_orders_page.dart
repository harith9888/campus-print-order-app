import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'edit_order_page.dart';

class AdminOrdersPage extends StatefulWidget {
  const AdminOrdersPage({super.key});

  @override
  State<AdminOrdersPage> createState() => _AdminOrdersPageState();
}

class _AdminOrdersPageState extends State<AdminOrdersPage> {
  static const _networkTimeout = Duration(seconds: 8);

  final _pinController = TextEditingController();
  List<Map<String, dynamic>>? _orders;
  String? _error;
  bool _loading = false;

  Future<void> loadOrders() async {
    if (_loading) return;
    final pin = _pinController.text.trim();
    if (!RegExp(r'^[0-9]{4}$').hasMatch(pin)) {
      setState(() => _error = 'Enter a four-digit admin PIN.');
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    final client = HttpClient()..connectionTimeout = _networkTimeout;
    try {
      final request = await client
          .getUrl(Uri.parse('http://10.0.2.2:8765/orders'))
          .timeout(_networkTimeout);
      request.headers.set('X-Admin-Pin', pin);
      final response = await request.close().timeout(_networkTimeout);
      final body = await response.transform(utf8.decoder).join().timeout(
        _networkTimeout,
      );
      if (!mounted) return;

      if (response.statusCode == HttpStatus.forbidden) {
        setState(() {
          _orders = null;
          _error = 'Incorrect admin PIN.';
        });
      } else if (response.statusCode == HttpStatus.ok) {
        final data = jsonDecode(body) as Map<String, dynamic>;
        final orders = (data['orders'] as List).cast<Map<String, dynamic>>();
        setState(() => _orders = orders);
      } else {
        setState(() => _error = 'Could not load print orders.');
      }
    } on Exception {
      if (mounted) {
        setState(() => _error = 'Could not contact the order service.');
      }
    } finally {
      client.close(force: true);
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> editOrder(Map<String, dynamic> order) async {
    final updated = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute<Map<String, dynamic>>(
        builder: (context) => EditOrderPage(
          order: order,
          adminPin: _pinController.text.trim(),
        ),
      ),
    );
    if (!mounted || updated == null) return;

    setState(() {
      _orders = _orders!
          .map((item) => item['id'] == updated['id'] ? updated : item)
          .toList();
      _error = null;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Order #${updated['id']} updated.')),
    );
  }

  Future<void> deleteOrder(Map<String, dynamic> order) async {
    if (_loading) return;

    final id = order['id'];
    final name = order['document_name'];
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Delete order #$id?'),
        content: Text('Permanently remove "$name" from the orders list?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true || _loading) return;

    setState(() {
      _loading = true;
      _error = null;
    });
    final client = HttpClient()..connectionTimeout = _networkTimeout;
    try {
      final request = await client
          .openUrl('DELETE', Uri.parse('http://10.0.2.2:8765/orders/$id'))
          .timeout(_networkTimeout);
      request.headers.set('X-Admin-Pin', _pinController.text.trim());
      final response = await request.close().timeout(_networkTimeout);
      await response.drain<void>().timeout(_networkTimeout);
      if (!mounted) return;

      if (response.statusCode == HttpStatus.ok) {
        setState(() {
          _orders = _orders!.where((item) => item['id'] != id).toList();
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Order #$id deleted.')),
        );
      } else if (response.statusCode == HttpStatus.forbidden) {
        setState(() {
          _orders = null;
          _error = 'Incorrect admin PIN.';
        });
      } else {
        setState(() => _error = 'Could not delete the order.');
      }
    } on Exception {
      if (mounted) {
        setState(() => _error = 'Could not contact the order service.');
      }
    } finally {
      client.close(force: true);
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  void dispose() {
    _pinController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final orders = _orders;
    return Scaffold(
      appBar: AppBar(title: const Text('Admin Orders')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (orders == null) ...[
            TextField(
              controller: _pinController,
              enabled: !_loading,
              obscureText: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              maxLength: 4,
              decoration: const InputDecoration(
                labelText: 'Admin PIN',
                border: OutlineInputBorder(),
              ),
            ),
            ElevatedButton(
              onPressed: _loading ? null : loadOrders,
              child: const Text('Report View'),
            ),
          ] else
            OutlinedButton(
              onPressed: _loading ? null : loadOrders,
              child: const Text('Refresh orders'),
            ),
          if (_loading) const LinearProgressIndicator(),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (orders != null && orders.isEmpty)
            const ListTile(title: Text('No print orders yet.')),
          if (orders != null)
            for (final order in orders)
              Card(
                child: Column(
                  children: [
                    ListTile(
                      title: Text('#${order['id']}  ${order['document_name']}'),
                      subtitle: Text(
                        'Student: ${order['username']}\n'
                        '${order['pages']} pages × ${order['copies']} copies',
                      ),
                      trailing: Text(
                        '${(order['total_baisa'] / 1000).toStringAsFixed(3)} OMR',
                      ),
                      isThreeLine: true,
                    ),
                    OverflowBar(
                      alignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: _loading ? null : () => editOrder(order),
                          child: const Text('Edit Order'),
                        ),
                        TextButton(
                          onPressed: _loading ? null : () => deleteOrder(order),
                          child: const Text('Delete Order'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}
