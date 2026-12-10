import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';
import 'package:veryfyd/shared/media/media_url.dart';

void main() {
  setUp(() => dotenv.clean());
  tearDown(() => dotenv.clean());

  test('environment hosts route reads', () {
    dotenv.loadFromString(
      envString:
          'MEDIA_CDN_HOST= CDN.EXAMPLE.COM \n'
          'MEDIA_STORAGE_HOST=storage.example.com',
    );
    expect(MediaUrl.displayHost, 'cdn.example.com');
    expect(
      MediaUrl.forDisplay('https://storage.example.com/user/a?sig=b'),
      'https://cdn.example.com/user/a?sig=b',
    );
  });

  test('blank hosts fall back and full URLs are rejected', () {
    dotenv.loadFromString(envString: 'MEDIA_CDN_HOST=\nMEDIA_STORAGE_HOST=');
    expect(MediaUrl.displayHost, 'dev-blob.veryfyd.com');
    expect(
      MediaUrl.storageHost,
      'developerstoragebackend.blob.core.windows.net',
    );
    dotenv.loadFromString(
      envString: 'MEDIA_CDN_HOST=https://cdn.example.com/user',
    );
    expect(() => MediaUrl.displayHost, throwsArgumentError);
  });
  const path = '/user/folder/photo%20one.jpg?sv=1&sig=a%2Bb';

  test('display references use the blob domain and preserve signed paths', () {
    expect(
      ImageRepository.sanitizeImageReference(
        'https://${MediaUrl.storageHost}$path',
      ),
      'https://${MediaUrl.displayHost}$path',
    );
    expect(
      MediaUrl.forDisplay('https://${MediaUrl.displayHost}$path'),
      'https://${MediaUrl.displayHost}$path',
    );
    expect(
      MediaUrl.forDisplay('https://example.com/user/a'),
      'https://example.com/user/a',
    );
  });
}
