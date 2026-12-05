#!/usr/bin/env python3
"""
Re-upload altered 3D models to the EXACT Firebase Storage paths the app reads,
preserving each file's existing download token so the app's hard-coded URLs keep
working (no app code change needed).

Why this script exists:
  - The app reads from bucket `integrated-health-app-285e9.firebasestorage.app`.
    The Admin SDK's DEFAULT bucket is often `<project>.appspot.com`, so a naive
    upload lands in the wrong bucket and the app never sees it.
  - A plain re-upload generates a NEW download token, which breaks the app's
    saved URL. This script sets the token back to the one the app already uses.

Usage:
  pip install firebase-admin
  python upload_models.py --key /path/to/serviceAccountKey.json --dir /path/to/your/glb_folder

  # preview without uploading:
  python upload_models.py --key key.json --dir ./models --dry-run

Only files whose names match an entry in model_manifest.json are uploaded;
anything else in the folder is listed and skipped (so you can't upload to a
wrong/unknown path by accident). Subfolders are searched too.
"""
import argparse
import base64
import hashlib
import json
import os
import sys

BUCKET = "integrated-health-app-285e9.firebasestorage.app"
MANIFEST = os.path.join(os.path.dirname(os.path.abspath(__file__)), "model_manifest.json")

CONTENT_TYPES = {".glb": "model/gltf-binary", ".mp4": "video/mp4"}


def md5_b64(path):
    h = hashlib.md5()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return base64.b64encode(h.digest()).decode()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--key", required=True, help="serviceAccountKey.json path")
    ap.add_argument("--dir", required=True, help="folder with your altered model files")
    ap.add_argument("--dry-run", action="store_true", help="show plan, upload nothing")
    ap.add_argument("--only", nargs="*", default=None,
                    help="optional: only these file names (e.g. breech.glb cephalic.glb)")
    args = ap.parse_args()

    with open(MANIFEST) as f:
        manifest = json.load(f)

    # Find candidate files on disk (recursively), keyed by basename.
    local = {}
    for root, _dirs, files in os.walk(args.dir):
        for name in files:
            if name.lower().endswith((".glb", ".mp4")):
                local.setdefault(name, os.path.join(root, name))

    import firebase_admin
    from firebase_admin import credentials, storage

    firebase_admin.initialize_app(credentials.Certificate(args.key), {"storageBucket": BUCKET})
    bucket = storage.bucket()

    to_do = sorted(n for n in local if n in manifest and (not args.only or n in args.only))
    skipped = sorted(n for n in local if n not in manifest)

    print(f"Bucket: {BUCKET}")
    print(f"Found {len(local)} model/video files on disk; {len(to_do)} match the app, "
          f"{len(skipped)} unknown (skipped).\n")

    changed = unchanged = failed = 0
    for name in to_do:
        path = manifest[name]["path"]
        token = manifest[name]["token"]
        src = local[name]
        local_md5 = md5_b64(src)

        blob = bucket.blob(path)
        try:
            blob.reload()
            server_md5 = blob.md5_hash
        except Exception:
            server_md5 = None

        if server_md5 == local_md5:
            print(f"  = unchanged  {name}  (server already matches your file)")
            unchanged += 1
            continue

        print(f"  {'~ would upload' if args.dry_run else '> uploading'}  {name}  -> {path}")
        if args.dry_run:
            changed += 1
            continue

        try:
            ctype = CONTENT_TYPES.get(os.path.splitext(name)[1].lower(), "application/octet-stream")
            # Preserve the app's existing download token so its URL keeps working.
            blob.metadata = {"firebaseStorageDownloadTokens": token}
            blob.upload_from_filename(src, content_type=ctype)
            blob.patch()  # ensure token metadata is persisted
            blob.reload()
            ok = blob.md5_hash == local_md5
            print(f"      done ({blob.size/1e6:.2f} MB, md5 {'OK' if ok else 'MISMATCH'}, token preserved)")
            changed += 1 if ok else 0
            failed += 0 if ok else 1
        except Exception as e:
            print(f"      FAILED: {e}")
            failed += 1

    print(f"\nSummary: {changed} uploaded/updated, {unchanged} already current, {failed} failed.")
    if skipped:
        print("\nSkipped (name not used by the app — check spelling/path):")
        for n in skipped:
            print("   ", n)
    print("\nNote: devices cache models. After uploading, use the in-app re-download "
          "(the circular-arrow button) on a model, or clear app data, to pull the new copy.")


if __name__ == "__main__":
    main()
