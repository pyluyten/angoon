enum Hosting {
  github('GitHub', 'github.com', '/new', '/settings/keys'),
  gitlab('GitLab', 'gitlab.com', '/projects/new', '/-/settings/repository');

  const Hosting(this.label, this.host, this.newPath, this.settings);
  final String label;
  final String host;
  final String newPath;
  final String settings;

  Uri get createUrl => Uri.https(host, newPath);

  Project? project(String input) {
    var path = input.trim();
    // Only strip a known host. Never redirect the browser to user input.
    for (final prefix in ['https://$host/', 'git@$host:', 'ssh://git@$host/']) {
      if (path.startsWith(prefix)) {
        path = path.substring(prefix.length).replaceFirst(RegExp(r'/$'), '');
        break;
      }
    }
    path = path.replaceFirst(RegExp(r'\.git$'), '');
    final parts = path.split('/');
    if (parts.length < 2 || (this == github && parts.length != 2)) return null;
    final valid = RegExp(r'^[a-zA-Z0-9_][a-zA-Z0-9_.-]*$');
    if (parts.any((part) => !valid.hasMatch(part) || part.endsWith('.'))) {
      return null;
    }
    return Project('git@$host:$path.git', Uri.https(host, '/$path$settings'));
  }
}

class Project {
  const Project(this.address, this.settingsUrl);
  final String address;
  final Uri settingsUrl;
}
