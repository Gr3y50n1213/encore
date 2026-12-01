// The seasons turn round south of the equator (recaps and time capsules), as the
// Android app works it out (`RecapRules.southern`): the computer's region is enough,
// plus a southern time zone.
import 'dart:io';

const _southern = {
  'AR', 'AU', 'BO', 'BR', 'BW', 'CL', 'FJ', 'LS', 'MG', 'MU', 'MW', 'MZ', 'NA', 'NC', 'NZ',
  'PE', 'PY', 'SZ', 'TO', 'UY', 'VU', 'WS', 'ZA', 'ZM', 'ZW', 'AO', 'PF', 'CK', 'FK', 'RE',
};

/// `locale` as the system writes it ("en_AU.UTF-8", "en-AU"); `zone` a time zone's
/// IANA name (Linux) or Windows' name for it ("AUS Eastern Standard Time").
bool southern(String locale, String zone) {
  final country = RegExp(r'^[a-z]{2,3}(?:[_-][A-Z][a-z]{3})?[_-]([A-Z]{2})\b').firstMatch(locale)?.group(1);
  if (_southern.contains(country)) return true;
  if (zone.startsWith('Australia/') || zone.startsWith('Antarctica/')) return true;
  if (zone == 'Pacific/Auckland' || zone == 'Pacific/Chatham') return true;
  return RegExp(r'^(AUS |Aus |Cen\. Australia|E\. Australia|W\. Australia|Tasmania|Lord Howe|New Zealand|Chatham)')
      .hasMatch(zone);
}

/// This computer's time zone: the IANA name where Linux keeps it, else the system's.
String timeZoneName() {
  if (Platform.isLinux) {
    try {
      final target = Link('/etc/localtime').targetSync();
      final at = target.indexOf('zoneinfo/');
      if (at >= 0) return target.substring(at + 'zoneinfo/'.length);
    } on FileSystemException {
      // Not a link: the short name will do.
    }
  }
  return DateTime.now().timeZoneName;
}

/// Whether this computer's seasons are the southern hemisphere's.
final bool southernHere = southern(Platform.localeName, timeZoneName());
