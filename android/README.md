# DOCUMENT PRINT PORTAL Android Apps

This Android project builds two separate debug APKs from the existing portal website:

- Retailer: https://document-print-portal.pages.dev/customer.html
- Admin: https://document-print-portal.pages.dev/admin.html

Both apps use the existing website UI and Supabase login; the Android shell does not contain API secrets or payment credentials.

## Build

GitHub Actions automatically builds both APKs when files under `android/` change. It can also be started manually from **Actions → Build Retailer and Admin Android APKs → Run workflow**.

After a successful run, download the artifact named `document-print-portal-android-apks`. It contains separate Retailer and Admin APK files.

These are debug/test APKs, not Play Store release packages. A release build requires a securely managed signing key. Do not commit signing keys, passwords, service-role keys, or recharge API secrets to this repository.

## Notes

- The Retailer app opens the retailer dashboard.
- The Admin app opens the admin dashboard.
- External government/payment links open in the Android browser.
- File selection and downloads are supported by the WebView wrapper.
