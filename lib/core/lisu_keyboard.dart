import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Port of src/lib/lisuKeyboard.ts — Microsoft "Lisu (Basic)" layout
/// (CLDR lis-t-k0-windows), keyed by physical key.
///
/// In the native app the same mapping is applied while a canvas text element
/// is being edited and "Lisu keyboard" mode is enabled: physical keystrokes
/// insert Lisu (Fraser) characters instead of the platform layout's text.
class LisuKeyboard {
  LisuKeyboard._();

  // PhysicalKeyboardKey has custom ==/hashCode, so these maps are final
  // (not const) per the analyzer rule const_map_key_not_primitive_equality.
  static final Map<PhysicalKeyboardKey, String> base = {
    PhysicalKeyboardKey.keyW: 'ꓪ',
    PhysicalKeyboardKey.keyE: 'ꓰ',
    PhysicalKeyboardKey.keyR: 'ꓣ',
    PhysicalKeyboardKey.keyT: 'ꓔ',
    PhysicalKeyboardKey.keyY: 'ꓬ',
    PhysicalKeyboardKey.keyU: 'ꓴ',
    PhysicalKeyboardKey.keyI: 'ꓲ',
    PhysicalKeyboardKey.keyO: 'ꓳ',
    PhysicalKeyboardKey.keyP: 'ꓑ',
    PhysicalKeyboardKey.keyA: 'ꓮ',
    PhysicalKeyboardKey.keyS: 'ꓢ',
    PhysicalKeyboardKey.keyD: 'ꓓ',
    PhysicalKeyboardKey.keyF: 'ꓝ',
    PhysicalKeyboardKey.keyG: 'ꓖ',
    PhysicalKeyboardKey.keyH: 'ꓧ',
    PhysicalKeyboardKey.keyJ: 'ꓙ',
    PhysicalKeyboardKey.keyK: 'ꓗ',
    PhysicalKeyboardKey.keyL: 'ꓡ',
    PhysicalKeyboardKey.semicolon: 'ꓼ',
    PhysicalKeyboardKey.quote: 'ʼ',
    PhysicalKeyboardKey.keyZ: 'ꓜ',
    PhysicalKeyboardKey.keyX: 'ꓫ',
    PhysicalKeyboardKey.keyC: 'ꓚ',
    PhysicalKeyboardKey.keyV: 'ꓦ',
    PhysicalKeyboardKey.keyB: 'ꓐ',
    PhysicalKeyboardKey.keyN: 'ꓠ',
    PhysicalKeyboardKey.keyM: 'ꓟ',
    PhysicalKeyboardKey.minus: '‐',
    PhysicalKeyboardKey.equal: '꓿',
  };

  static final Map<PhysicalKeyboardKey, String> shifted = {
    PhysicalKeyboardKey.keyW: 'ꓹꓼ',
    PhysicalKeyboardKey.keyE: 'ꓱ',
    PhysicalKeyboardKey.keyR: 'ꓤ',
    PhysicalKeyboardKey.keyT: 'ꓕ',
    PhysicalKeyboardKey.keyY: 'ꓻ',
    PhysicalKeyboardKey.keyU: 'ꓵ',
    PhysicalKeyboardKey.keyI: '꓾',
    PhysicalKeyboardKey.keyO: 'ˍ',
    PhysicalKeyboardKey.keyP: 'ꓒ',
    PhysicalKeyboardKey.keyA: 'ꓯ',
    PhysicalKeyboardKey.keyS: 'ꓸꓼ',
    PhysicalKeyboardKey.keyD: 'ꓷ',
    PhysicalKeyboardKey.keyF: 'ꓞ',
    PhysicalKeyboardKey.keyG: 'ꓨ',
    PhysicalKeyboardKey.keyH: 'ꓺ',
    PhysicalKeyboardKey.keyJ: 'ꓩ',
    PhysicalKeyboardKey.keyK: 'ꓘ',
    PhysicalKeyboardKey.keyL: 'ꓶ',
    PhysicalKeyboardKey.semicolon: 'ꓽ',
    PhysicalKeyboardKey.keyC: 'ꓛ',
    PhysicalKeyboardKey.keyV: 'ꓥ',
    PhysicalKeyboardKey.keyB: 'ꓭ',
    PhysicalKeyboardKey.keyN: '',
  };

  /// Returns the Lisu text to insert for [key], or null when the key is not
  /// mapped (or a ctrl/meta/alt modifier is held — those pass through).
  static String? mapKey(
    PhysicalKeyboardKey key, {
    required bool shift,
    bool ctrl = false,
    bool meta = false,
    bool alt = false,
  }) {
    if (ctrl || meta || alt) return null;
    return shift ? shifted[key] : base[key];
  }
}
