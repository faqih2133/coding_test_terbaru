import { onCall } from "firebase-functions/v2/https";
import * as logger from "firebase-functions/logger";
import * as admin from "firebase-admin";
import fetch from "node-fetch";
import { defineSecret } from "firebase-functions/params";

admin.initializeApp();
const db = admin.firestore();
const storage = admin.storage().bucket();

const IMAGE_PROVIDER = process.env.IMAGE_PROVIDER ?? "stub";
const NANOBANANA_API_KEY = defineSecret("NANOBANANA_API_KEY");
const GEMINI_API_KEY = defineSecret("GEMINI_API_KEY");

type GeneratePayload = {
	userId: string;
	photoId: string;
	originalUrl: string;
	categories?: string[];
};

export const generateScenes = onCall<GeneratePayload>(
	{ cors: true, secrets: [NANOBANANA_API_KEY, GEMINI_API_KEY] },
	async (request) => {
	const data = request.data;
	if (!data?.userId || !data?.photoId || !data?.originalUrl) {
		throw new Error("Missing required fields: userId, photoId, originalUrl");
	}
	// Require auth and ownership
	const authUid = request.auth?.uid;
	if (!authUid) {
		throw new Error("UNAUTHENTICATED");
	}
	if (authUid !== data.userId) {
		throw new Error("PERMISSION_DENIED");
	}
	const categories = data.categories && data.categories.length > 0 ? data.categories : ["beach", "city", "road trip"];
	logger.info("Starting generation", { userId: data.userId, photoId: data.photoId, categories });

	// Update status
	await db.collection("users").doc(data.userId).collection("photos").doc(data.photoId).set({
		status: "generating",
		updatedAt: admin.firestore.FieldValue.serverTimestamp(),
	}, { merge: true });

	// Choose provider via env
	const provider = IMAGE_PROVIDER; // "nanobanana" | "gemini" | "stub"
	const nanoKey = NANOBANANA_API_KEY.value();
	const geminiKey = GEMINI_API_KEY.value();

	const generated: Array<{ url: string; category: string }> = [];
	try {
		if (provider === "stub" || (!nanoKey && !geminiKey)) {
			// Stub mode: return placeholder images (unsplash) for demo
			for (const cat of categories) {
				generated.push({
					url: `https://source.unsplash.com/featured/800x800/?${encodeURIComponent(cat)}`,
					category: cat,
				});
			}
		} else if (provider === "nanobanana") {
			// Example pseudo-call; replace with real NanoBanana endpoint and payload
			for (const cat of categories) {
				const resp = await fetch("https://api.nanobanana.ai/v1/generate", {
					method: "POST",
					headers: {
						"Content-Type": "application/json",
						"Authorization": `Bearer ${nanoKey}`,
					},
					body: JSON.stringify({
						prompt: `Place this person into a ${cat} travel scene suitable for Instagram.`,
						image_url: data.originalUrl,
						num_images: 1,
					}),
				});
				if (!resp.ok) {
					throw new Error(`NanoBanana error: ${resp.status} ${await resp.text()}`);
				}
				const json: any = await resp.json();
				// Expecting json.images[0].url or similar; adjust as per real API
				const imageUrl = json?.images?.[0]?.url;
				if (!imageUrl) throw new Error("No image returned from NanoBanana");
				generated.push({ url: imageUrl, category: cat });
			}
		} else if (provider === "gemini") {
			// Example pseudo-call; replace with real Gemini Image API/Vertex request
			for (const cat of categories) {
				const resp = await fetch("https://generativelanguage.googleapis.com/v1beta/images:generate?key=" + geminiKey, {
					method: "POST",
					headers: { "Content-Type": "application/json" },
					body: JSON.stringify({
						prompt: `Compose a ${cat} travel/lifestyle scene using the subject from the reference image. Instagram ready.`,
						referenceImages: [{ uri: data.originalUrl }],
						numImages: 1,
					}),
				});
				if (!resp.ok) {
					throw new Error(`Gemini error: ${resp.status} ${await resp.text()}`);
				}
				const json: any = await resp.json();
				// Adjust for real response shape
				const imageUrl = json?.images?.[0]?.uri;
				if (!imageUrl) throw new Error("No image returned from Gemini");
				generated.push({ url: imageUrl, category: cat });
			}
		}

		// Copy generated images into Firebase Storage for sensitive handling
		const genColRef = db.collection("users").doc(data.userId).collection("photos").doc(data.photoId).collection("generated");
		const writes: Array<Promise<unknown>> = [];
		for (const item of generated) {
			const docRef = genColRef.doc();
			// Fetch and upload
			const res = await fetch(item.url);
			if (!res.ok) throw new Error(`Failed to fetch generated image: ${res.status}`);
			const arrayBuffer = await res.arrayBuffer();
			const buffer = Buffer.from(arrayBuffer);
			const storagePath = `users/${data.userId}/generated/${data.photoId}/${docRef.id}.jpg`;
			const file = storage.file(storagePath);
			await file.save(buffer, {
				contentType: "image/jpeg",
				metadata: {
					cacheControl: "private, max-age=3600",
				},
			});
			// Time-limited signed URL for immediate client display; client can also access via Firebase Storage SDK
			const [signedUrl] = await file.getSignedUrl({
				action: "read",
				expires: Date.now() + 1000 * 60 * 60 * 24 * 7, // 7 days
			});
			writes.push(docRef.set({
				storagePath,
				downloadUrl: signedUrl,
				category: item.category,
				createdAt: admin.firestore.FieldValue.serverTimestamp(),
			}));
		}
		writes.push(db.collection("users").doc(data.userId).collection("photos").doc(data.photoId).update({
			status: "completed",
			updatedAt: admin.firestore.FieldValue.serverTimestamp(),
		}));
		await Promise.all(writes);
	} catch (err: any) {
		logger.error("Generation failed", { error: err?.message ?? String(err) });
		await db.collection("users").doc(data.userId).collection("photos").doc(data.photoId).set({
			status: "error",
			errorMessage: err?.message ?? String(err),
			updatedAt: admin.firestore.FieldValue.serverTimestamp(),
		}, { merge: true });
		throw err;
	}

	return { ok: true };
});


