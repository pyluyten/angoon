# Hierarchy

| Folder     |                                |
| ---------- | ------------------------------ |
| lib        | flutter iface, editor, storage |
| lib native | bridge dart->rust              |
| rust src   | git, ssh                       |
| android    | os specific                    |
| linux      | os specific                    |
| test       | flutter + rust                 |
| tool       | compile, demo, test            |


# android

- app private storage. libgit2 has full access without permission.
- angoon shares read only & only content, not `.git`, keys, ..

 # Commands

`./tool/lab make check` after change
`./tool/lab` for linux
`./flutter run` for android
