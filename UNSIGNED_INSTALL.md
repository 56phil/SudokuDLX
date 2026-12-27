# Installing an unsigned build

`build-app.sh` signs the bundle ad-hoc (`codesign --sign -`). That is enough for
the Mac that built it and for local use, but Gatekeeper still quarantines the
copy on any other machine, because the signature carries no Developer ID.

To open it there:

1. Drag `SudokuDLX.app` into `/Applications`.
2. Right-click the app and choose **Open**, then confirm **Open** in the dialog.
   Double-clicking first shows the "unidentified developer" refusal instead.
3. If the app was transferred in a zip, clear the quarantine bit first:

   ```sh
   xattr -dr com.apple.quarantine /Applications/SudokuDLX.app
   ```

Verify what is on disk:

```sh
codesign --verify --deep --strict --verbose=2 /Applications/SudokuDLX.app
```

For distribution to other people, sign with a Developer ID Application
certificate and notarize with `notarytool` instead of the ad-hoc signature.
