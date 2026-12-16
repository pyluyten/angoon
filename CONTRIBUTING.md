# techs

dart flutter git2 

## Arch Linux


```sh
sudo pacman -S --needed make
make arch-deps
```

Install [SDK Flutter stable](https://docs.flutter.dev/install/manual)

```sh
export PATH="$HOME/develop/flutter/bin:$PATH"
make doctor
make build
make check
make demo
```

`make run` for the persistent profile.

## NixOS

```sh
./tool/lab demo
./tool/lab
./tool/lab bash
```



# Hierarchy

See tool/README for more information

| Folder     |                                |
| ---------- | ------------------------------ |
| lib        | flutter iface, editor, storage |
| lib native | bridge dart->rust              |
| rust src   | git, ssh                       |
| android    | os specific                    |
| linux      | os specific                    |
| test       | flutter + rust                 |
| tool       | compile, demo, test            |


# android principles

- app private storage. libgit2 has full access without permission.
- angoon shares read only & only content, not `.git`, keys, ..

