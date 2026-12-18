import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../config/app_router.dart';
import '../../models/attendance.dart';
import '../../models/field_work.dart';
import '../../models/workspace.dart';
import '../../services/attendance_device.dart';
import '../../services/field_service.dart';
import '../../widgets/first_run_components.dart';
import '../attendance/attendance_components.dart';
import '../attendance/office_map.dart' show formatDistanceMetres;
import 'field_components.dart';
import 'visit_start_sheet.dart';

class CustomersPage extends StatefulWidget {
  const CustomersPage({super.key, required this.member});
  final WorkspaceMembership member;

  @override
  State<CustomersPage> createState() => _CustomersPageState();
}

class _CustomersPageState extends State<CustomersPage> {
  final _search = TextEditingController();
  List<FieldCustomer> _customers = [];
  CustomerCriteria _criteria = const CustomerCriteria();
  AttendanceFix? _origin;
  Timer? _debounce;
  bool _loading = true;
  bool _more = false;
  bool _map = false;
  int _generation = 0;
  int _mapVersion = 0;
  String? _error;
  String? _selected;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _load({bool append = false}) async {
    final generation = ++_generation;
    final service = context.read<FieldService>();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await service.customers(
        widget.member,
        query: _search.text.trim(),
        criteria: _criteria,
        location: _origin,
        offset: append ? _customers.length : 0,
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        _customers = append ? [..._customers, ...result.items] : result.items;
        _mapVersion++;
        _more = result.hasMore;
        if (!_customers.any((item) => item.id == _selected)) _selected = null;
      });
    } catch (error) {
      if (mounted && generation == _generation) {
        setState(() => _error = FieldService.message(error, 'customers'));
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _loading = false);
      }
    }
  }

  void _searchChanged(String _) {
    _debounce?.cancel();
    _generation++;
    setState(() => _loading = true);
    _debounce = Timer(const Duration(milliseconds: 250), _load);
  }

  Future<void> _apply(CustomerCriteria criteria) async {
    if (criteria.needsLocation) {
      final device = context.read<AttendanceDevice>();
      try {
        final fix = await device.locate(requestPermission: true);
        if (!mounted) return;
        _origin = fix;
      } on LocationProblem catch (error) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Enable location to filter by distance.'),
            action: SnackBarAction(
              label: 'Settings',
              onPressed: () => device.openLocationSettings(error),
            ),
          ),
        );
        return;
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Couldn’t find your location. Try again.'),
            ),
          );
        }
        return;
      }
    }
    _debounce?.cancel();
    _criteria = criteria;
    await _load();
  }

  Future<void> _filters() async {
    final criteria = await showAttendanceSheet<CustomerCriteria>(
      context,
      _FilterSheet(initial: _criteria),
    );
    if (mounted && criteria != null) await _apply(criteria);
  }

  Future<void> _add() async {
    final customer = await context.push<FieldCustomer>(AppRoutes.newCustomer);
    if (!mounted || customer == null) return;
    unawaited(_load());
    await context.push<void>(AppRoutes.customer(customer.id, saved: true));
    if (mounted) await _load();
  }

  Future<void> _detail(FieldCustomer customer) async {
    await context.push<void>(AppRoutes.customer(customer.id));
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final selected = _customers
        .where((item) => item.id == _selected)
        .firstOrNull;
    return Scaffold(
      backgroundColor: attendanceBackground,
      appBar: AppBar(
        title: const Text('Customers'),
        actions: [
          IconButton(
            tooltip: _map ? 'Show customer list' : 'Show customer map',
            onPressed: () => setState(() => _map = !_map),
            icon: Icon(_map ? Icons.list : Icons.map_outlined),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 10),
            child: IconButton.filled(
              tooltip: 'Add new customer',
              onPressed: _add,
              icon: const Icon(Icons.add),
            ),
          ),
        ],
      ),
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 7),
                  child: TextField(
                    controller: _search,
                    textInputAction: TextInputAction.search,
                    maxLength: 160,
                    onChanged: _searchChanged,
                    decoration: InputDecoration(
                      counterText: '',
                      hintText: 'Search name, area or phone',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_search.text.isNotEmpty)
                            IconButton(
                              tooltip: 'Clear search',
                              onPressed: () {
                                _search.clear();
                                _searchChanged('');
                              },
                              icon: const Icon(Icons.close),
                            ),
                          IconButton(
                            tooltip: 'Filters',
                            onPressed: _filters,
                            icon: const Icon(Icons.tune),
                          ),
                        ],
                      ),
                      filled: true,
                      fillColor: Colors.white,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
                SizedBox(
                  height: 47,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    children: [
                      _quick(
                        'All',
                        _criteria.category == null &&
                            _criteria.status == null &&
                            !_criteria.needsLocation,
                        const CustomerCriteria(),
                      ),
                      _quick(
                        'Nearby',
                        _criteria.sort == 'nearest',
                        const CustomerCriteria(
                          sort: 'nearest',
                          maxDistance: 10000,
                        ),
                      ),
                      _quick(
                        'Due for visit',
                        _criteria.status == 'due',
                        const CustomerCriteria(status: 'due', sort: 'due'),
                      ),
                      _quick(
                        'Wholesale',
                        _criteria.category == CustomerCategory.wholesale,
                        const CustomerCriteria(
                          category: CustomerCategory.wholesale,
                        ),
                      ),
                    ],
                  ),
                ),
                if (_loading) const LinearProgressIndicator(minHeight: 2),
                if (_error case final error?)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: FieldError(error, retry: _load),
                  ),
                Expanded(
                  child: _customers.isEmpty
                      ? (_loading || _error != null
                            ? const SizedBox.shrink()
                            : _empty())
                      : _map
                      ? _customerMap(selected)
                      : RefreshIndicator(
                          onRefresh: _load,
                          child: ListView.separated(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.all(16),
                            itemCount: _customers.length + (_more ? 1 : 0),
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 7),
                            itemBuilder: (context, index) {
                              if (index == _customers.length) {
                                return TextButton(
                                  onPressed: _loading
                                      ? null
                                      : () => _load(append: true),
                                  child: const Text('Load more customers'),
                                );
                              }
                              final item = _customers[index];
                              return AttendanceCard(
                                padding: EdgeInsets.zero,
                                child: FieldCustomerTile(
                                  name: item.name,
                                  subtitle:
                                      '${item.address} · ${item.category.label}\n${_status(item)}',
                                  onTap: () => _detail(item),
                                  trailing: item.distance == null
                                      ? const Icon(Icons.chevron_right)
                                      : Text(
                                          formatDistanceMetres(item.distance!),
                                        ),
                                ),
                              );
                            },
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _status(FieldCustomer customer) {
    if (customer.due) return 'Due for visit';
    if (customer.lastVisited == null) return 'Never visited';
    return 'Visited ${DateFormat.MMMd().format(customer.lastVisited!.toLocal())}';
  }

  Widget _quick(String label, bool selected, CustomerCriteria criteria) =>
      Padding(
        padding: const EdgeInsetsDirectional.only(end: 6),
        child: ChoiceChip(
          label: Text(label),
          selected: selected,
          onSelected: (_) => _apply(criteria),
        ),
      );

  Widget _empty() => Center(
    child: Padding(
      padding: const EdgeInsets.all(25),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircleAvatar(
            radius: 26,
            backgroundColor: Colors.white,
            child: Icon(Icons.search_off, color: FirstRunColors.blue),
          ),
          const SizedBox(height: 12),
          const Text(
            'No customers found',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          const Text(
            'Check the spelling, adjust the filters or add a customer.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _add,
            icon: const Icon(Icons.add),
            label: const Text('Add new customer'),
          ),
        ],
      ),
    ),
  );

  Widget _customerMap(FieldCustomer? selected) => Stack(
    fit: StackFit.expand,
    children: [
      FieldMap(
        key: ValueKey(_mapVersion),
        pins: [
          for (final customer in _customers)
            FieldMapPin(
              customer.location,
              color: customerStatusColor(customer),
              selected: customer.id == _selected,
              onTap: () => setState(() => _selected = customer.id),
            ),
        ],
      ),
      if (_more)
        PositionedDirectional(
          top: 8,
          end: 8,
          child: FilledButton.tonal(
            onPressed: _loading ? null : () => _load(append: true),
            child: const Text('Load more customers'),
          ),
        ),
      if (selected != null)
        PositionedDirectional(
          bottom: 30,
          start: 14,
          end: 14,
          child: AttendanceCard(
            padding: EdgeInsets.zero,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FieldCustomerTile(
                  name: selected.name,
                  subtitle: selected.address,
                  onTap: () => _detail(selected),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    TextButton.icon(
                      onPressed: () =>
                          customerDirections(context, selected.location),
                      icon: const Icon(Icons.directions_outlined),
                      label: const Text('Directions'),
                    ),
                    FilledButton(
                      onPressed: () async {
                        await beginFieldVisit(context, widget.member, selected);
                        if (mounted) await _load();
                      },
                      child: const Text('Start visit'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
    ],
  );
}

class _FilterSheet extends StatefulWidget {
  const _FilterSheet({required this.initial});
  final CustomerCriteria initial;
  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late var _category = widget.initial.category;
  late var _state = widget.initial.status;
  late var _sort = widget.initial.sort;
  late bool _limit = widget.initial.maxDistance != null;
  late double _km = (widget.initial.maxDistance ?? 10000) / 1000;

  @override
  Widget build(BuildContext context) => AttendanceSheet(
    title: 'Filters',
    children: [
      Align(
        alignment: AlignmentDirectional.centerEnd,
        child: TextButton(
          onPressed: () => setState(() {
            _category = null;
            _state = null;
            _sort = 'name';
            _limit = false;
            _km = 10;
          }),
          child: const Text('Reset'),
        ),
      ),
      const Text('Sort by'),
      Wrap(
        spacing: 6,
        children: [
          for (final (key, name) in const [
            ('nearest', 'Nearest first'),
            ('due', 'Due for visit'),
            ('name', 'Name A–Z'),
            ('recent', 'Last visited'),
          ])
            ChoiceChip(
              label: Text(name),
              selected: _sort == key,
              onSelected: (_) => setState(() => _sort = key),
            ),
        ],
      ),
      const Text('Category'),
      Wrap(
        spacing: 6,
        children: [
          for (final category in CustomerCategory.values)
            FilterChip(
              label: Text(category.label),
              selected: _category == category,
              onSelected: (value) =>
                  setState(() => _category = value ? category : null),
            ),
        ],
      ),
      const Text('Visit status'),
      Wrap(
        spacing: 6,
        children: [
          for (final (key, name) in const [
            ('due', 'Due today'),
            ('recent', 'Visited this week'),
            ('older', 'Older visits'),
            ('never', 'Never visited'),
          ])
            FilterChip(
              label: Text(name),
              selected: _state == key,
              onSelected: (value) =>
                  setState(() => _state = value ? key : null),
            ),
        ],
      ),
      SwitchListTile(
        value: _limit,
        contentPadding: EdgeInsets.zero,
        title: const Text('Limit distance'),
        onChanged: (value) => setState(() => _limit = value),
      ),
      if (_limit)
        Slider(
          min: 1,
          max: 50,
          divisions: 49,
          value: _km,
          label: 'Within ${_km.round()} km',
          onChanged: (value) => setState(() => _km = value),
        ),
      FirstRunButton(
        label: 'Show customers',
        onPressed: () => Navigator.pop(
          context,
          CustomerCriteria(
            category: _category,
            status: _state,
            sort: _sort,
            maxDistance: _limit ? _km * 1000 : null,
          ),
        ),
      ),
    ],
  );
}
