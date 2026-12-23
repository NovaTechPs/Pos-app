import 'dart:async';

import 'package:flutter/material.dart';

import '../models/sale_data.dart';
import '../services/api_client.dart';
import '../services/api_exception.dart';
import '../services/customer_service.dart';
import '../services/management_service.dart';
import '../services/saved_copy.dart';
import '../services/statement_service.dart';
import '../widgets/record_form_dialog.dart';
import '../widgets/record_list.dart';

/// «الزبائن» or «الموردون»: balances, account statements and adding an account.
class PartiesScreen extends StatefulWidget {
  const PartiesScreen({
    super.key,
    required this.user,
    this.suppliers = false,
    this.service = const ManagementService(),
    this.customerService,
  });

  final Map<String, dynamic> user;
  final bool suppliers;
  final ManagementService service;
  final CustomerService? customerService;

  @override
  State<PartiesScreen> createState() => _PartiesScreenState();
}

class _PartiesScreenState extends State<PartiesScreen> {
  final _list = GlobalKey<RecordListState>();
  late final _customers = widget.customerService ?? CustomerService();

  static const _balances = {
    'all': 'الكل',
    'debit': 'عليه رصيد',
    'credit': 'له رصيد',
    'settled': 'مسدد',
  };
  String _balance = 'all';

  Future<Map<String, dynamic>> _load(int _) async {
    if (widget.suppliers) return widget.service.suppliers();
    // Customers come from the list the sale screens keep, with those added on this device.
    final rows = await _customers.fetchCustomers(
      preferCache: ApiClient.offline.value,
    );
    return {
      'customers': rows,
      if (_customers.lastFetchOffline)
        SavedCopy.savedAtKey: ApiClient.cachedAt.value,
    };
  }

  /// The server answers with every account; suppliers only sell to the store.
  bool _shown(Map<String, dynamic> party) {
    if (party['type'] == (widget.suppliers ? 'customer' : 'supplier')) {
      return false;
    }
    final balance = SaleData.number(party['current_balance']) ?? 0;
    return switch (_balance) {
      'debit' => balance > 0,
      'credit' => balance < 0,
      'settled' => balance == 0,
      _ => true,
    };
  }

  Future<void> _add() async {
    var message = 'تمت الإضافة.';
    final saved = await showRecordForm(
      context,
      title: widget.suppliers ? 'إضافة مورد' : 'إضافة زبون',
      fields: const [
        RecordField('name', 'الاسم', required: true),
        RecordField('phone', 'الهاتف'),
        RecordField('email', 'البريد الإلكتروني'),
        RecordField('tax_number', 'الرقم الضريبي'),
        RecordField('address', 'العنوان'),
      ],
      save: (values) async {
        if (widget.suppliers) {
          await widget.service.addSupplier(values);
          message = 'تمت إضافة المورد.';
          return;
        }
        final result = await _customers.createCustomer(
          name: values['name'] as String,
          phone: values['phone'] as String?,
          email: values['email'] as String?,
          taxNumber: values['tax_number'] as String?,
          address: values['address'] as String?,
          branchId: SaleData.id(widget.user['branch_id']),
        );
        message = '${result['message'] ?? message}';
        if (result['success'] != true) throw ApiException(message);
      },
    );
    if (!saved || !mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
    unawaited(_list.currentState?.reload());
  }

  void _open(Map<String, dynamic> party) {
    final id = SaleData.id(party['id']);
    if (id == null || id < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'حساب جديد لم يُرحّل بعد؛ كشف حسابه يتوفر بعد الترحيل.',
          ),
        ),
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PartyStatementScreen(id: id, name: '${party['name']}'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: Text(widget.suppliers ? 'الموردون' : 'الزبائن'),
        actions: [
          IconButton(
            tooltip: 'تحديث',
            onPressed: () => _list.currentState?.reload(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        onPressed: _add,
        icon: const Icon(Icons.person_add_alt_1),
        label: Text(widget.suppliers ? 'إضافة مورد' : 'إضافة زبون'),
      ),
      body: RecordList(
        key: _list,
        load: _load,
        listKey: widget.suppliers ? 'suppliers' : 'customers',
        empty: widget.suppliers ? 'لا يوجد موردون.' : 'لا يوجد زبائن.',
        searchLabel: 'بحث بالاسم أو الرمز أو الهاتف',
        searchText: (party) =>
            '${party['name']} ${party['code'] ?? ''} ${party['phone'] ?? ''}',
        where: _shown,
        header: Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final entry in _balances.entries)
                ChoiceChip(
                  label: Text(entry.value),
                  selected: _balance == entry.key,
                  onSelected: (_) => setState(() => _balance = entry.key),
                ),
            ],
          ),
        ),
        itemBuilder: (_, party) => Card(
          child: ListTile(
            title: Text(
              '${party['name'] ?? ''}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              [
                if ('${party['phone'] ?? ''}'.isNotEmpty) '${party['phone']}',
                if (party['offline_pending'] == true)
                  'محفوظ على الجهاز — بانتظار الترحيل',
              ].join(' · '),
            ),
            trailing: PartyBalance(party['current_balance']),
            onTap: () => _open(party),
          ),
        ),
      ),
    ),
  );
}

/// A party's balance as the web reads it: above zero the party owes the store.
class PartyBalance extends StatelessWidget {
  const PartyBalance(this.balance, {super.key});
  final Object? balance;

  @override
  Widget build(BuildContext context) {
    final value = SaleData.number(balance) ?? 0;
    return Text(
      value == 0
          ? 'مسدد'
          : '${value > 0 ? 'عليه' : 'له'} ${value.abs().toStringAsFixed(2)}',
      style: TextStyle(
        fontWeight: FontWeight.w700,
        color: value == 0
            ? Colors.grey.shade700
            : value > 0
            ? Colors.red.shade700
            : Colors.green.shade700,
      ),
    );
  }
}

/// One party's account statement; opens from its last copy without internet.
class PartyStatementScreen extends StatefulWidget {
  const PartyStatementScreen({super.key, required this.id, required this.name});
  final int id;
  final String name;

  @override
  State<PartyStatementScreen> createState() => _PartyStatementScreenState();
}

class _PartyStatementScreenState extends State<PartyStatementScreen> {
  Map<String, dynamic>? _statement;

  Future<Map<String, dynamic>> _load(int _) async {
    final statement = await StatementService.fetchPartyStatement(widget.id);
    if (mounted) setState(() => _statement = statement);
    return {
      ...statement,
      // The latest movement first, as the other lists.
      'transactions': [...?statement['transactions'] as List?].reversed
          .toList(),
    };
  }

  Future<void> _print() async {
    final statement = _statement!;
    try {
      await StatementService.generateCustomerStatement(
        customer: Map<String, dynamic>.from(statement['party'] as Map),
        transactions: statement['transactions'] as List? ?? [],
        savedAt: SavedCopy.savedAt(statement),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذرت طباعة كشف الحساب: $error')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: Text('كشف حساب ${widget.name}'),
        actions: [
          IconButton(
            tooltip: 'طباعة',
            onPressed: _statement == null ? null : _print,
            icon: const Icon(Icons.print_outlined),
          ),
        ],
      ),
      body: RecordList(
        load: _load,
        listKey: 'transactions',
        empty: 'لا توجد حركات على هذا الحساب.',
        header: _statement == null
            ? null
            : Card(
                child: ListTile(
                  title: const Text('الرصيد الحالي'),
                  trailing: PartyBalance(_statement!['current_balance']),
                ),
              ),
        itemBuilder: (_, row) => Card(
          child: ListTile(
            title: Text('${row['type'] ?? ''}'),
            subtitle: Text('${row['date'] ?? ''} · ${row['notes'] ?? ''}'),
            trailing: Text(
              (SaleData.number(row['amount']) ?? 0).toStringAsFixed(2),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ),
    ),
  );
}
