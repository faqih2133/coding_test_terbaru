import 'dart:async';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:insta_travel_scenes/firebase_options.dart';
import 'package:provider/provider.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    print('✅ Firebase initialized successfully');
  } catch (e, st) {
    print('❌ Firebase initialization failed: $e');
    print(st);
  }

  if (FirebaseAuth.instance.currentUser == null) {
    await FirebaseAuth.instance.signInAnonymously();
  }

  runApp(const MyApp());
}


class MyApp extends StatelessWidget {
	const MyApp({super.key});

	@override
	Widget build(BuildContext context) {
		return MultiProvider(
			providers: [
				ChangeNotifierProvider(create: (_) => PhotoState()),
			],
			child: MaterialApp(
				title: 'Insta Travel Scenes',
				theme: ThemeData(
					colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
					useMaterial3: true,
				),
				home: const HomePage(),
			),
		);
	}
}

class PhotoState extends ChangeNotifier {
	PhotoState() {
		_refreshStream();
	}

	bool _isGenerating = false;
	String? _errorMessage;
	DocumentSnapshot<Map<String, dynamic>>? _currentPhotoDoc;
	StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _generatedStreamSub;
	List<QueryDocumentSnapshot<Map<String, dynamic>>> _generated = [];

	bool get isGenerating => _isGenerating;
	String? get errorMessage => _errorMessage;
	DocumentSnapshot<Map<String, dynamic>>? get currentPhotoDoc => _currentPhotoDoc;
	List<QueryDocumentSnapshot<Map<String, dynamic>>> get generatedDocs => _generated;

	Future<void> pickAndUpload() async {
		_errorMessage = null;
		notifyListeners();
		try {
			final picker = ImagePicker();
			final picked = await picker.pickImage(source: ImageSource.gallery, maxWidth: 2048);
			if (picked == null) return;
			final user = FirebaseAuth.instance.currentUser!;

			// Create Firestore doc
			final photosCol = FirebaseFirestore.instance.collection('users').doc(user.uid).collection('photos');
			final newDoc = await photosCol.add({
				'createdAt': FieldValue.serverTimestamp(),
				'status': 'uploaded',
			});
			_currentPhotoDoc = await newDoc.get();
			_refreshStream();
			notifyListeners();

			// Upload to Storage
			final file = File(picked.path);
			final ref = FirebaseStorage.instance.ref().child('users/${user.uid}/original/${newDoc.id}.jpg');
			await ref.putFile(file);
			final url = await ref.getDownloadURL();

			// Update doc with original url
			await newDoc.update({'originalUrl': url, 'status': 'ready'});
			_currentPhotoDoc = await newDoc.get();
			notifyListeners();
		} catch (e) {
			_errorMessage = 'Upload failed: $e';
			notifyListeners();
		}
	}

	Future<void> generateScenes({List<String>? categories}) async {
		if (_currentPhotoDoc == null) {
			_errorMessage = 'Please upload a photo first.';
			notifyListeners();
			return;
		}
		_errorMessage = null;
		_isGenerating = true;
		notifyListeners();
		try {
			final user = FirebaseAuth.instance.currentUser!;
			final data = _currentPhotoDoc!.data();
			if (data == null || data['originalUrl'] == null) {
				throw 'Original image missing';
			}
			final HttpsCallable callable = FirebaseFunctions.instance.httpsCallable('generateScenes');
			await callable.call<Map<String, dynamic>>({
				'userId': user.uid,
				'photoId': _currentPhotoDoc!.id,
				'originalUrl': data['originalUrl'],
				'categories': categories ?? ['beach', 'city', 'road trip'],
			});

			// Results will stream via Firestore listener
		} catch (e) {
			_errorMessage = 'Generation failed: $e';
		} finally {
			_isGenerating = false;
			notifyListeners();
		}
	}

	void _refreshStream() {
		_generatedStreamSub?.cancel();
		_generated = [];
		if (_currentPhotoDoc != null) {
			_generatedStreamSub = _currentPhotoDoc!.reference
				.collection('generated')
				.orderBy('createdAt', descending: true)
				.snapshots()
				.listen((event) {
					_generated = event.docs;
					notifyListeners();
				});
		}
	}

	@override
	void dispose() {
		_generatedStreamSub?.cancel();
		super.dispose();
	}
}

class HomePage extends StatelessWidget {
	const HomePage({super.key});

	@override
	Widget build(BuildContext context) {
		final state = context.watch<PhotoState>();
		final theme = Theme.of(context);
		return Scaffold(
			appBar: AppBar(
				title: const Text('Insta Travel Scenes'),
			),
			body: SafeArea(
				child: SingleChildScrollView(
					padding: const EdgeInsets.all(16),
					child: Column(
						crossAxisAlignment: CrossAxisAlignment.stretch,
						children: [
							Card(
								clipBehavior: Clip.antiAlias,
								child: Padding(
									padding: const EdgeInsets.all(16),
									child: Column(
										crossAxisAlignment: CrossAxisAlignment.stretch,
										children: [
											Text('1. Upload a photo', style: theme.textTheme.titleMedium),
											const SizedBox(height: 12),
											ElevatedButton.icon(
												onPressed: state.isGenerating ? null : () => context.read<PhotoState>().pickAndUpload(),
												icon: const Icon(Icons.file_upload),
												label: const Text('Select from gallery'),
											),
											if (state.currentPhotoDoc?.data()?['originalUrl'] != null) ...[
												const SizedBox(height: 12),
												AspectRatio(
													aspectRatio: 4/3,
													child: CachedNetworkImage(
														imageUrl: state.currentPhotoDoc!.data()!['originalUrl'],
														fit: BoxFit.cover,
													),
												),
											]
										],
									),
								),
							),
							const SizedBox(height: 16),
							Card(
								clipBehavior: Clip.antiAlias,
								child: Padding(
									padding: const EdgeInsets.all(16),
									child: Column(
										crossAxisAlignment: CrossAxisAlignment.stretch,
										children: [
											Text('2. Generate scenes', style: theme.textTheme.titleMedium),
											const SizedBox(height: 12),
											ElevatedButton.icon(
												onPressed: state.isGenerating ? null : () => context.read<PhotoState>().generateScenes(),
												icon: state.isGenerating ? const SizedBox(
													width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2),
												) : const Icon(Icons.auto_awesome),
												label: Text(state.isGenerating ? 'Generating…' : 'Create travel vibes'),
											),
											if (state.errorMessage != null) ...[
												const SizedBox(height: 8),
												Text(state.errorMessage!, style: TextStyle(color: theme.colorScheme.error)),
											]
										],
									),
								),
							),
							const SizedBox(height: 16),
							Card(
								clipBehavior: Clip.antiAlias,
								child: Padding(
									padding: const EdgeInsets.all(16),
									child: Column(
										crossAxisAlignment: CrossAxisAlignment.stretch,
										children: [
											Text('3. Results', style: theme.textTheme.titleMedium),
											const SizedBox(height: 12),
											if (state.generatedDocs.isEmpty)
												const Text('No generated images yet.'),
											if (state.generatedDocs.isNotEmpty)
												GridView.builder(
													shrinkWrap: true,
													physics: const NeverScrollableScrollPhysics(),
													itemCount: state.generatedDocs.length,
													gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
														crossAxisCount: 2,
														mainAxisSpacing: 8,
														crossAxisSpacing: 8,
														childAspectRatio: 1,
													),
													itemBuilder: (context, index) {
														final doc = state.generatedDocs[index];
														final data = doc.data();
														final displayUrl = (data['downloadUrl'] ?? data['url']) as String?;
														return ClipRRect(
															borderRadius: BorderRadius.circular(8),
															child: Stack(
																fit: StackFit.expand,
																children: [
																	if (displayUrl != null)
																		CachedNetworkImage(
																			imageUrl: displayUrl,
																			fit: BoxFit.cover,
																		)
																	else
																		const ColoredBox(color: Color(0x11000000)),
																	if (data['category'] != null)
																		Align(
																			alignment: Alignment.bottomLeft,
																			child: Container(
																				color: Colors.black54,
																				padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
																				child: Text(
																					data['category'],
																					style: const TextStyle(color: Colors.white),
																				),
																			),
																		),
																],
															),
														);
													},
												),
										],
									),
								),
							),
						],
					),
				),
			),
		);
	}
}
