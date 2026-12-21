import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:second_look/data/listing_repo.dart';

/// The `listings_insert` policy in migration 0003 only accepts a photo_url
/// that matches an anchored pattern. This reads the pattern out of the SQL so
/// the test and the migration cannot drift apart, and checks that the URL the
/// app itself produces (the storage client's `getPublicUrl`) matches while
/// hostile values do not.
void main() {
  final sql = File('supabase/migrations/0003_privacy.sql').readAsStringSync();
  final allow = RegExp(r"photo_url ~ '([^']+)'").firstMatch(sql)!.group(1)!;
  final deny = RegExp(r"photo_url !~ '([^']+)'").firstMatch(sql)!.group(1)!;
  final allowRe = RegExp(allow);
  final denyRe = RegExp(deny);

  bool accepted(String url) =>
      url.length <= 500 && allowRe.hasMatch(url) && !denyRe.hasMatch(url);

  const ref = 'fldyadktabmkosfmmyrq'; // this project's ref, hard-coded in 0003_privacy.sql
  const base = 'https://$ref.supabase.co/storage/v1/object/public/listing-photos';

  test('the pattern is anchored and found in the migration', () {
    expect(allow, startsWith('^https://'));
    expect(allow, endsWith(r'$'));
  });

  test('the app upload URL shape passes (getPublicUrl of a uuid.jpg)', () {
    final name = newListingPhotoPath();
    expect(accepted('$base/$name'), isTrue);
    expect(accepted('$base/0b1f3c2e-aaaa-4bbb-8ccc-123456789abc.jpg'), isTrue);
  });

  test('hostile and malformed values are rejected', () {
    final bad = <String, String>{
      'other host': 'https://evil.example/storage/v1/object/public/listing-photos/x.jpg',
      'supabase look-alike host':
          'https://$ref.supabase.co.evil.example/storage/v1/object/public/listing-photos/x.jpg',
      'short project ref':
          'https://abc.supabase.co/storage/v1/object/public/listing-photos/x.jpg',
      'uppercase ref':
          'https://ABCDEFGHIJ0123456789.supabase.co/storage/v1/object/public/listing-photos/x.jpg',
      'query string': '$base/x.jpg?track=1',
      'fragment': '$base/x.jpg#frag',
      'dot-dot segment': '$base/../../secret.jpg',
      'encoded dot': '$base/%2e%2e/x.jpg',
      'percent encoding': '$base/a%20b.jpg',
      'http scheme':
          'http://$ref.supabase.co/storage/v1/object/public/listing-photos/x.jpg',
      'userinfo':
          'https://evil@$ref.supabase.co/storage/v1/object/public/listing-photos/x.jpg',
      'userinfo as host':
          'https://$ref.supabase.co@evil.example/storage/v1/object/public/listing-photos/x.jpg',
      'port':
          'https://$ref.supabase.co:8443/storage/v1/object/public/listing-photos/x.jpg',
      'missing bucket path': 'https://$ref.supabase.co/x.jpg',
      'other bucket':
          'https://$ref.supabase.co/storage/v1/object/public/other-bucket/x.jpg',
      'empty object name': '$base/',
      'space': '$base/a b.jpg',
      'javascript scheme': 'javascript:alert(1)//storage/v1/object/public/listing-photos/',
      'newline': '$base/x.jpg\nhttps://evil.example',
    };
    bad.forEach((why, url) {
      expect(accepted(url), isFalse, reason: why);
    });
  });
}
