import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/shared/image/models/image_model.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';
import 'package:veryfyd/shared/widgets/circular_profile_picture.dart';

class _Images extends Mock implements ImageRepository {}

void main() {
  testWidgets('parent rebuilds retain an in-flight avatar lookup', (tester) async {
    final images = _Images();
    final pending = Completer<ImageModel>();
    when(() => images.getImageFileUrl('user', 'avatar', width: ImageRepository.thumbnailImageWidth))
        .thenAnswer((_) => pending.future);
    Future<void> pump(double radius) => tester.pumpWidget(MaterialApp(home: Scaffold(
      body: CircularProfilePicture(imageUrl: 'avatar', useAppImage: true,
        radius: radius, imageRepository: images),
    )));
    await pump(10);
    final lookup = tester.widget<FutureBuilder<String>>(find.byType(FutureBuilder<String>)).future;
    await pump(12);
    expect(tester.widget<FutureBuilder<String>>(find.byType(FutureBuilder<String>)).future, same(lookup));
    pending.complete(ImageModel(imageUrl: ''));
    await tester.pump();
    await pump(14);
    verify(() => images.getImageFileUrl('user', 'avatar', width: ImageRepository.thumbnailImageWidth)).called(1);
  });

  testWidgets('a changed avatar source replaces the lookup and ignores old completion', (tester) async {
    final images = _Images();
    final old = Completer<ImageModel>();
    final next = Completer<ImageModel>();
    when(() => images.getImageFileUrl('user', 'old', width: ImageRepository.thumbnailImageWidth))
        .thenAnswer((_) => old.future);
    when(() => images.getImageFileUrl('user', 'next', width: ImageRepository.thumbnailImageWidth))
        .thenAnswer((_) => next.future);
    Future<void> pump(String id) => tester.pumpWidget(MaterialApp(home: Scaffold(
      body: CircularProfilePicture(imageUrl: id, useAppImage: true, imageRepository: images),
    )));
    await pump('old');
    final oldLookup = tester.widget<FutureBuilder<String>>(find.byType(FutureBuilder<String>)).future;
    await pump('next');
    expect(tester.widget<FutureBuilder<String>>(find.byType(FutureBuilder<String>)).future, isNot(same(oldLookup)));
    old.complete(ImageModel(imageUrl: 'https://example.com/stale.jpg'));
    await tester.pump();
    expect(tester.widget<CircleAvatar>(find.byType(CircleAvatar)).backgroundImage, isNull);
    next.complete(ImageModel(imageUrl: ''));
    await tester.pump();
    verify(() => images.getImageFileUrl('user', 'next', width: ImageRepository.thumbnailImageWidth)).called(1);
  });
}
