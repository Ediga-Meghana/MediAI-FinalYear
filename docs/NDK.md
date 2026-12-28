# Fix the NDK build error on your laptop

Your earlier build asked for Android NDK 28.2.13676358 and sdkmanager.bat exited with 0xC0000409. The ndk directory listing was empty, so the NDK was not detected at the expected SDK path. Do not modify flutter.ndkVersion or random Gradle lines just to bypass the error.

1. Unplug the phone. Open Android Studio.
2. Welcome page > More Actions > SDK Manager (or Tools > SDK Manager with a project open).
3. Confirm SDK location: C:\Users\ediga\AppData\Local\Android\sdk.
4. SDK Tools > Show Package Details > NDK (Side by side). Expand and select 28.2.13676358, then Apply > OK and wait for successful download/extraction.
5. In PowerShell check:
   ```powershell
   Test-Path "$env:LOCALAPPDATA\Android\sdk\ndk\28.2.13676358\source.properties"
   Get-ChildItem "$env:LOCALAPPDATA\Android\sdk\ndk"
   ```
6. The first command must say True. If the version is not listed or installation fails, send the SDK Tools screenshot and installer error. Check SDK location and available storage. The CLI crashed previously, so use the GUI rather than repeating the same failed CLI command. If your generated Flutter scaffold asks for a different version, install that exact version through SDK Manager.
7. After successful installation and scaffold generation, run from frontend:
   ```powershell
   flutter clean
   flutter pub get
   flutter devices --device-timeout 30
   flutter run -d ZD222FSL2N
   ```
   If the app starts but cannot sign in, see README step 5 for backend and adb reverse.

Official reference: https://developer.android.com/studio/projects/install-ndk (install a specific version). No need to reinstall Java or Flutter, and Visual Studio desktop is unnecessary for Android.
