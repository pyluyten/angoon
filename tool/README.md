# Angoon development tools

Run commands from the project root.

| File | Purpose |
| --- | --- |
| `lab` | Launch Angoon on Linux with `./tool/lab`. Uses Nix on NixOS and the local SDK elsewhere. |
| `check-linux.sh` | Check Linux dependencies and run Flutter Doctor with `make doctor`. |
| `android-rust.sh` | Build the native Git library for Android. Gradle calls this automatically. |
| `demo.sh` | Start a disposable local SSH server and notebook with `./tool/lab demo` or `./tool/lab conflicts`. |
| `demo_test.dart` | Test cloning, editing and pushing with `./tool/lab demo --test`. |
| `conflicts_test.dart` | Test merge preview, cancellation, resolution and push with `./tool/lab conflicts --test`. |
| `test-ssh.sh` | Run Rust SSH integration tests with `make test-ssh`. |
| `test-keyring.sh` | Test SSH key storage in an isolated Linux keyring with `make test-keyring`. |
