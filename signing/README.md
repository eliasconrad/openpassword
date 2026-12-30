# Signing for the macOS AutoFill extension

The AutoFill entitlement (`com.apple.developer.authentication-services.autofill-credential-provider`)
needs a provisioning profile in the app and in the extension. `Scripts/package_app.sh` adds the
extension only when it signs with a Developer ID and both files are here:

- `app.provisionprofile` for `eu.eliasconrad.openpassword`
- `autofill.provisionprofile` for `eu.eliasconrad.openpassword.autofill`

Both App IDs have the AutoFill Credential Provider capability. Create the profiles
(Developer ID, type `MAC_APP_DIRECT`) with the App Store Connect API:

```bash
asc profiles create --bundle <bundle-id-resource> --certificate <developer-id-cert-id> \
  --profile-type MAC_APP_DIRECT --name "OpenPassword Developer ID"
```

Decode `profileContent` (base64) into the file. Profiles expire with the certificate.
The files are not in git.
