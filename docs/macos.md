# Nabi Dental Clinic on macOS

The clinic Mac opens one application. That application starts PostgreSQL 16 and the clinic server on this computer, then shows the same clinic screens. Docker Desktop is not used.

Clinic records, X-rays, avatars, the database password, and the sign-in secret stay in:

`~/Library/Application Support/NabiDental/`

Replacing the application does not delete that folder.

This repository was prepared on Windows. The `.app` and `.dmg` have to be built on the Intel Mac. They have not been compiled or run from Windows.

## For the clinic

1. Open the `Nabi Dental Clinic` disk image.
2. Drag **Nabi Dental Clinic** onto **Applications**.
3. Open it from Applications or the Dock.
4. The first time, macOS may say the app is from an unidentified developer. Right-click the app, choose **Open**, then choose **Open** again. After that, a normal double-click is enough.
5. Wait on the “Starting the clinic...” screen. The first open creates the local database. Later opens are shorter.
6. Closing the window stops the clinic server and database. Opening the app starts them again. A Mac restart does not require any extra steps.
7. Other computers on the network cannot connect to the database or the clinic server. Both listen only on this Mac.

The Windows computers keep using Docker and the existing desktop shortcut. This Mac setup does not change them.

### Moving an existing clinic onto the Mac

1. On the current clinic computer, use **Settings → Backup & Restore → Save a copy for USB**.
2. Copy that zip to the Mac.
3. Open Nabi Dental Clinic and sign in.
4. Choose **Restore from a zip file** and type `RESTORE`.

The restore keeps a safety copy first. Patient records, treatments, expenses, and X-rays are placed in the Mac’s Application Support folder. Image paths from the older computer are matched to that folder when the files are present.

## For the person preparing the Intel Mac

The clinic MacBook Pro 2019 is an Intel Mac. Build the installer on that Mac, or on another Intel Mac. An Apple Silicon build will not run on it.

The Mac needs:

- Flutter, for this build only
- an internet connection for this build only
- no Docker, Homebrew, or separate Python install for the clinic owner

From the project folder:

```bash
chmod +x scripts/macos/*.sh
scripts/macos/assemble-runtime.sh x86_64
scripts/macos/package-app.sh
scripts/macos/package-dmg.sh
```

`assemble-runtime.sh` downloads Python 3.12.16 and PostgreSQL 16.16.0 for Intel macOS, checks the download, and installs the server libraries. The build stops if CITEXT, `psql`, `pg_dump`, `pg_restore`, or the bundled libraries are missing. The result is `dist/macos-runtime`. It is not committed and it does not contain clinic records.

`package-app.sh` builds the Flutter release app and copies the runtime inside it:

`nabi_dental_app/build/macos/Build/Products/Release/Nabi Dental Clinic.app`

`package-dmg.sh` writes `dist/Nabi Dental Clinic.dmg`.

Give the clinic the disk image. Do not copy `~/Library/Application Support/NabiDental` from a different unfinished install over a live clinic.

### What starts when the app opens

1. If the clinic is already running, the app only shows the window.
2. Otherwise it creates the Application Support folders.
3. It creates the database files only when `postgres/data` is empty. A folder that already has `PG_VERSION` is never initialized again. A folder with files but no `PG_VERSION` is left untouched.
4. PostgreSQL listens on `127.0.0.1:5433`.
5. The `citext` extension is created if needed.
6. Alembic runs `upgrade head`.
7. The existing seed runs. It does not duplicate the owner or the catalogs.
8. FastAPI listens on `127.0.0.1:8001`.
9. The app waits until `/ready` answers, then shows the clinic.

Closing the app stops the API, waits until that process has exited, and then stops PostgreSQL. It does not delete the data directory or the settings file.

A second open does not start a second database. macOS also keeps a second copy of the window from opening.

### Configuration

`~/Library/Application Support/NabiDental/config.env` is created on first launch with a generated database password and JWT secret. The file is readable only by the Mac user. The server loads this file through `ENV_FILE`, so the secret and the database URL come from the same place. The password is not written into the application or into normal log messages.

Uploads are stored under `uploads/`. New X-rays and avatars are stored as paths relative to that folder. Older absolute paths are still opened, and when the same file is found in the new folder the saved path is updated.

### Sandbox

The release app is not sandboxed. PostgreSQL has to create its own processes and write the database files, which the Mac App Sandbox blocks. The database and API are bound to localhost instead. Debug builds stay sandboxed and are allowed to call the local server while developing.

### While developing on the Mac

`flutter run -d macos` does not contain the bundled runtime. Start the services in a terminal first:

```bash
scripts/macos/assemble-runtime.sh x86_64
scripts/macos/nabi-service.sh start
flutter run -d macos
```

Stop them with `scripts/macos/nabi-service.sh stop` when you are finished. The packaged app does this by itself.

## Testing checklist

Run this on the Intel Mac. Do not mark it passed from Windows.

Fresh install:

- [ ] Open the app from Applications. No Terminal and no Docker window appear.
- [ ] The startup screen is replaced by the clinic sign-in screen.
- [ ] `~/Library/Application Support/NabiDental/postgres/data/PG_VERSION` exists.
- [ ] A second open brings the same window forward and does not add another `postgres` process.
- [ ] Quit the app. `postgres` and the clinic server process are gone.
- [ ] Open the app again. The same owner sign-in still works. The database was not created again.

Clinic work, with Wi-Fi turned off after the first successful open:

- [ ] Sign in.
- [ ] Add a patient and a treatment, then find them after a restart.
- [ ] Add an expense and open Reports. The totals include that expense.
- [ ] Add an X-ray, close the record, and open the X-ray again.
- [ ] Set a profile photo, quit, open the app, and confirm the photo is still there.

Network:

- [ ] From another device, a connection to this Mac on ports 5433 and 8001 does not succeed.

Upgrade:

- [ ] Replace the app in Applications with a newer build.
- [ ] The Application Support folder is still there and the same patients are visible.

Restore:

- [ ] Restore a clinic backup zip and type `RESTORE`.
- [ ] Patients, treatments, and X-rays from that backup open.
- [ ] The safety copy appears in the backup list.

Windows:

- [ ] The Windows shortcut still starts Docker and the existing clinic.
