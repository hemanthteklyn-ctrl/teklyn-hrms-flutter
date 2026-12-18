import 'dart:js_interop';

@JS('loadOfficeMap')
external JSPromise<JSBoolean> _load(JSString key);

Future<bool> loadBrowserOfficeMap() async {
  const key = String.fromEnvironment('OFFICE_MAPS_WEB_KEY');
  return (await _load(key.toJS).toDart).toDart;
}
