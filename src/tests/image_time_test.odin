#+test
package hello

import CF "core:sys/darwin/CoreFoundation"
import "core:testing"
import "core:time"

@(test)
image_time_reads_exif_offset_and_subseconds :: proc(t: ^testing.T) {
	properties := CF.DictionaryCreateMutable(nil, 0, nil, nil)
	exif := CF.DictionaryCreateMutable(nil, 0, nil, nil)
	defer CF.Release(properties)
	defer CF.Release(exif)
	CF.DictionarySetValue(properties, kCGImagePropertyExifDictionary, exif)
	CF.DictionarySetValue(exif, kCGImagePropertyExifDateTimeOriginal, CF.STR("2024:01:02 03:04:05"))
	CF.DictionarySetValue(exif, kCGImagePropertyExifOffsetTimeOriginal, CF.STR("+02:30"))
	CF.DictionarySetValue(exif, kCGImagePropertyExifSubsecTimeOriginal, CF.STR("1234567897"))

	actual, ok := get_image_time(properties)
	expected, expected_ok := time.components_to_time(2024, 1, 2, 0, 34, 5, 123456789)
	testing.expect(t, ok && expected_ok)
	testing.expect_value(t, actual, expected)

	CF.DictionarySetValue(exif, kCGImagePropertyExifOffsetTimeOriginal, CF.STR("-05:00"))
	actual, ok = get_image_time(properties)
	expected, expected_ok = time.components_to_time(2024, 1, 2, 8, 4, 5, 123456789)
	testing.expect(t, ok && expected_ok)
	testing.expect_value(t, actual, expected)
}

@(test)
image_time_uses_utc_when_offset_is_missing :: proc(t: ^testing.T) {
	properties := CF.DictionaryCreateMutable(nil, 0, nil, nil)
	exif := CF.DictionaryCreateMutable(nil, 0, nil, nil)
	defer CF.Release(properties)
	defer CF.Release(exif)
	CF.DictionarySetValue(properties, kCGImagePropertyExifDictionary, exif)
	CF.DictionarySetValue(exif, kCGImagePropertyExifDateTimeOriginal, CF.STR("2024:01:02 03:04:05"))
	CF.DictionarySetValue(exif, kCGImagePropertyExifSubsecTimeOriginal, CF.STR("12"))

	actual, ok := get_image_time(properties)
	expected, expected_ok := time.components_to_time(2024, 1, 2, 3, 4, 5, 120_000_000)
	testing.expect(t, ok && expected_ok)
	testing.expect_value(t, actual, expected)

	CF.DictionarySetValue(exif, kCGImagePropertyExifOffsetTimeOriginal, CF.STR("   :  "))
	unknown_offset, unknown_ok := get_image_time(properties)
	testing.expect(t, unknown_ok)
	testing.expect_value(t, unknown_offset, actual)
}

@(test)
image_time_rejects_missing_or_invalid_metadata :: proc(t: ^testing.T) {
	_, ok := get_image_time(nil)
	testing.expect(t, !ok)

	properties := CF.DictionaryCreateMutable(nil, 0, nil, nil)
	exif := CF.DictionaryCreateMutable(nil, 0, nil, nil)
	defer CF.Release(properties)
	defer CF.Release(exif)
	CF.DictionarySetValue(properties, kCGImagePropertyExifDictionary, exif)
	_, ok = get_image_time(properties)
	testing.expect(t, !ok)

	CF.DictionarySetValue(exif, kCGImagePropertyExifDateTimeOriginal, CF.kBooleanTrue)
	_, ok = get_image_time(properties)
	testing.expect(t, !ok)

	CF.DictionarySetValue(exif, kCGImagePropertyExifDateTimeOriginal, CF.STR("2024:02:30 03:04:05"))
	_, ok = get_image_time(properties)
	testing.expect(t, !ok)

	CF.DictionarySetValue(exif, kCGImagePropertyExifDateTimeOriginal, CF.STR("2024:01:02 03:04:05"))
	CF.DictionarySetValue(exif, kCGImagePropertyExifOffsetTimeOriginal, CF.STR("+02:99"))
	_, ok = get_image_time(properties)
	testing.expect(t, !ok)

	CF.DictionaryRemoveValue(exif, kCGImagePropertyExifOffsetTimeOriginal)
	CF.DictionarySetValue(exif, kCGImagePropertyExifSubsecTimeOriginal, CF.STR("12x"))
	_, ok = get_image_time(properties)
	testing.expect(t, !ok)
}
