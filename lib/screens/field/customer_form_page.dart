import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../config/app_router.dart';
import '../../controllers/journey_controller.dart';
import '../../models/field_work.dart';
import '../../models/workspace.dart';
import '../../services/attendance_device.dart';
import '../../services/field_service.dart';
import '../../widgets/first_run_components.dart';
import 'field_components.dart';

class CustomerFormPage extends StatefulWidget {
  const CustomerFormPage({super.key, required this.member});
  final WorkspaceMembership member;

  @override
  State<CustomerFormPage> createState() => _CustomerFormPageState();
}

class _CustomerFormPageState extends State<CustomerFormPage> {
  final _form = GlobalKey<FormState>();
  final _scroll = ScrollController();
  final _name = TextEditingController();
  final _contact = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _address = TextEditingController();
  final _notes = TextEditingController();
  final _requestId = const Uuid().v4();
  CustomerCategory _category = CustomerCategory.retail;
  LatLng? _location;
  String? _error;
  bool _busy = false;
  bool _locationError = false;

  @override
  void dispose() {
    _scroll.dispose();
    for (final field in [_name, _contact, _phone, _email, _address, _notes]) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _pickLocation() async {
    final site = context.read<JourneyController?>()?.context?.worksite;
    final result = await Navigator.of(context, rootNavigator: true)
        .push<LatLng>(
          MaterialPageRoute(
            builder: (_) => _CustomerLocationPicker(
              initial: _location,
              near: site == null ? null : LatLng(site.latitude, site.longitude),
            ),
          ),
        );
    if (mounted && result != null) {
      setState(() {
        _location = result;
        _locationError = false;
      });
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    final fieldsValid = _form.currentState!.validate();
    final point = _location;
    if (!fieldsValid || point == null) {
      setState(() {
        _locationError = point == null;
        _error = 'Fix the highlighted fields before saving.';
      });
      if (_scroll.hasClients) {
        await _scroll.animateTo(
          0,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final service = context.read<FieldService>();
    try {
      final customer = await service.createCustomer(widget.member, _requestId, {
        'name': _name.text.trim(),
        'contact_name': _contact.text.trim(),
        'phone': _normalizedPhone(_phone.text),
        'email': _email.text.trim(),
        'category': _category.code,
        'address': _address.text.trim(),
        'latitude': point.latitude,
        'longitude': point.longitude,
        'notes': _notes.text.trim(),
      });
      if (mounted) {
        if (context.canPop()) {
          context.pop(customer);
        } else {
          context.go(AppRoutes.customer(customer.id, saved: true));
        }
      }
    } catch (error) {
      if (mounted) {
        setState(() => _error = FieldService.message(error, 'customer save'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _normalizedPhone(String text) =>
      text.trim().replaceAll(RegExp(r'[\s()\-]'), '');

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('New customer'), centerTitle: true),
    body: SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 510),
          child: Form(
            key: _form,
            child: SingleChildScrollView(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: EdgeInsets.only(bottom: _error == null ? 0 : 12),
                    child: _error == null
                        ? const SizedBox.shrink()
                        : FieldError(_error!),
                  ),
                  _field(
                    _name,
                    'Business name *',
                    Icons.business_outlined,
                    max: 120,
                    validator: (value) => (value?.trim().length ?? 0) < 2
                        ? 'Enter the business name.'
                        : null,
                  ),
                  _field(
                    _contact,
                    'Contact person',
                    Icons.person_outline,
                    max: 120,
                  ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _field(
                          _phone,
                          'Phone *',
                          null,
                          max: 24,
                          type: TextInputType.phone,
                          validator: (value) =>
                              RegExp(r'^\+?[0-9]{8,15}$')
                                  .hasMatch(_normalizedPhone(value ?? ''))
                              ? null
                              : 'Enter a valid phone number.',
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<CustomerCategory>(
                          isExpanded: true,
                          initialValue: _category,
                          decoration: const InputDecoration(
                            labelText: 'Category',
                            border: OutlineInputBorder(),
                          ),
                          items: [
                            for (final category in CustomerCategory.values)
                              DropdownMenuItem(
                                value: category,
                                child: Text(
                                  category.label,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: _busy
                              ? null
                              : (value) {
                                  if (value != null) {
                                    setState(() => _category = value);
                                  }
                                },
                        ),
                      ),
                    ],
                  ),
                  _field(
                    _email,
                    'Email (optional)',
                    Icons.mail_outline,
                    max: 254,
                    type: TextInputType.emailAddress,
                    validator: (value) =>
                        value == null ||
                            value.trim().isEmpty ||
                            RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                                .hasMatch(value.trim())
                        ? null
                        : 'Enter a valid email address.',
                  ),
                  _field(
                    _address,
                    'Street address or landmark *',
                    Icons.location_on_outlined,
                    max: 250,
                    validator: (value) => (value?.trim().length ?? 0) < 3
                        ? 'Enter the customer address.'
                        : null,
                  ),
                  const Text(
                    'Location *',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 5),
                  if (_location case final point?)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: SizedBox(
                        height: 112,
                        child: FieldMap(
                          key: ValueKey(point),
                          pins: [FieldMapPin(point)],
                          interactive: false,
                        ),
                      ),
                    ),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _pickLocation,
                    icon: const Icon(Icons.edit_location_alt_outlined),
                    label: Text(
                      _location == null ? 'Pick location' : 'Adjust location',
                    ),
                  ),
                  if (_locationError)
                    const Text(
                      'Pin the customer location.',
                      style: TextStyle(color: FirstRunColors.error),
                    ),
                  const SizedBox(height: 10),
                  _field(_notes, 'Notes', Icons.notes, max: 1000, lines: 3),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
    bottomNavigationBar: SafeArea(
      minimum: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 10),
        child: FirstRunButton(
          label: 'Save customer',
          loading: _busy,
          onPressed: _save,
          showArrow: false,
        ),
      ),
    ),
  );

  Widget _field(
    TextEditingController controller,
    String label,
    IconData? icon, {
    required int max,
    TextInputType? type,
    int lines = 1,
    String? Function(String?)? validator,
  }) => Padding(
    key: ValueKey(label),
    padding: const EdgeInsets.only(bottom: 13),
    child: TextFormField(
      controller: controller,
      maxLength: max,
      maxLines: lines,
      enabled: !_busy,
      keyboardType: type,
      validator: validator,
      decoration: InputDecoration(
        labelText: label,
        counterText: '',
        prefixIcon: icon == null ? null : Icon(icon, size: 19),
        border: const OutlineInputBorder(),
      ),
    ),
  );
}

class _CustomerLocationPicker extends StatefulWidget {
  const _CustomerLocationPicker({this.initial, this.near});
  final LatLng? initial;
  final LatLng? near;
  @override
  State<_CustomerLocationPicker> createState() =>
      _CustomerLocationPickerState();
}

class _CustomerLocationPickerState extends State<_CustomerLocationPicker> {
  final _map = MapController();
  final _coordinates = TextEditingController();
  late LatLng? _pin = widget.initial;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _coordinates.dispose();
    _map.dispose();
    super.dispose();
  }

  void _select(LatLng point, {bool center = false}) {
    final next = LatLng(
      point.latitude.clamp(-85, 85).toDouble(),
      ((point.longitude + 180) % 360) - 180,
    );
    if (center) _map.move(next, 16);
    setState(() {
      _pin = next;
      _error = null;
    });
  }

  void _enterCoordinates(String text) {
    final parts = text.split(',');
    final lat = parts.length == 2 ? double.tryParse(parts[0].trim()) : null;
    final lng = parts.length == 2 ? double.tryParse(parts[1].trim()) : null;
    if (lat == null ||
        lng == null ||
        !lat.isFinite ||
        !lng.isFinite ||
        lat.abs() > 85 ||
        lng.abs() > 180) {
      setState(
        () => _error = 'Enter latitude and longitude separated by a comma.',
      );
      return;
    }
    _select(LatLng(lat, lng), center: true);
  }

  Future<void> _useLocation() async {
    if (_busy) return;
    final device = context.read<AttendanceDevice>();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final fix = await device.locate(requestPermission: true);
      if (mounted) _select(LatLng(fix.latitude, fix.longitude), center: true);
    } on LocationProblem catch (problem) {
      if (mounted) {
        setState(
          () => _error = 'Location is unavailable. Move the pin or enable location in Settings.',
        );
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(_error!),
            action: SnackBarAction(
              label: 'Settings',
              onPressed: () => device.openLocationSettings(problem),
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () =>
              _error = 'Couldn’t get your location. Place the pin on the map.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    resizeToAvoidBottomInset: true,
    appBar: AppBar(title: const Text('Pick location'), centerTitle: true),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            controller: _coordinates,
            onSubmitted: _enterCoordinates,
            decoration: InputDecoration(
              hintText: 'Latitude, longitude',
              prefixIcon: const Icon(Icons.search),
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                tooltip: 'Locate coordinates',
                icon: const Icon(Icons.arrow_forward),
                onPressed: () => _enterCoordinates(_coordinates.text),
              ),
            ),
          ),
        ),
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              FieldMap(
                controller: _map,
                pins: [
                  if (_pin case final point?)
                    FieldMapPin(point, color: Colors.red),
                ],
                center: widget.initial ?? widget.near,
                onTap: _select,
                onPan: _select,
              ),
              PositionedDirectional(
                bottom: 25,
                end: 12,
                child: IconButton.filled(
                  tooltip: 'Use current location',
                  onPressed: _busy ? null : _useLocation,
                  icon: _busy
                      ? const SizedBox.square(
                          dimension: 17,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.my_location),
                ),
              ),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_error case final error?) FieldError(error),
                Text(
                  _pin == null
                      ? 'Tap the map or use your current location.'
                      : '${_pin!.latitude.toStringAsFixed(5)}, ${_pin!.longitude.toStringAsFixed(5)}',
                ),
                const SizedBox(height: 9),
                FirstRunButton(
                  label: 'Confirm location',
                  onPressed: _pin == null
                      ? null
                      : () => Navigator.pop(context, _pin),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}
