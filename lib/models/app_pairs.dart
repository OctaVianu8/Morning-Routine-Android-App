import 'limit.dart';

typedef AppPair = ({String package, List<String> sites, bool social});

/// Apps and the websites that are the same thing.
const appPairs = <AppPair>[
  (package: 'com.instagram.android', sites: ['instagram.com'], social: true),
  (package: 'com.google.android.youtube', sites: ['youtube.com'], social: false),
  (package: 'app.morphe.android.youtube', sites: ['youtube.com'], social: false),
  (package: 'com.zhiliaoapp.musically', sites: ['tiktok.com'], social: true),
  (package: 'com.reddit.frontpage', sites: ['reddit.com'], social: true),
  (package: 'com.facebook.katana', sites: ['facebook.com'], social: true),
  (package: 'com.twitter.android', sites: ['x.com'], social: true),
  (package: 'com.snapchat.android', sites: ['snapchat.com'], social: true),
  (package: 'com.pinterest', sites: ['pinterest.com'], social: true),
  (package: 'com.instagram.barcelona', sites: ['threads.com', 'threads.net'], social: true),
  (package: 'com.linkedin.android', sites: ['linkedin.com'], social: true),
  (package: 'tv.twitch.android.app', sites: ['twitch.tv'], social: false),
  (package: 'com.netflix.mediaclient', sites: ['netflix.com'], social: false),
  (package: 'com.discord', sites: ['discord.com'], social: false),
  (package: 'com.ninegag.android.app', sites: ['9gag.com'], social: true),
];

/// What "no social media" means until the user picks something else.
final socialPackages = [for (final p in appPairs) if (p.social) p.package];
final socialSites = [for (final p in appPairs) if (p.social) ...p.sites];

/// The websites of [packages] that [sites] doesn't cover yet.
List<String> missingSites(List<String> packages, List<String> sites) => {
      for (final p in appPairs)
        if (packages.contains(p.package))
          for (final s in p.sites)
            if (!AppLimit(id: '', sites: sites).coversSite(s)) s,
    }.toList();

/// [packages] and [sites] plus their other halves. A half that already has a
/// limit is left alone, and only [installed] apps are added.
({List<String> packages, List<String> sites}) withPairs(
  List<String> packages,
  List<String> sites, {
  required Set<String> installed,
  required List<AppLimit> limits,
}) =>
    (
      packages: {
        ...packages,
        for (final p in appPairs)
          if (p.sites.any(sites.contains) &&
              installed.contains(p.package) &&
              !limits.any((l) => l.coversApp(p.package)))
            p.package,
      }.toList(),
      sites: {
        ...sites,
        for (final p in appPairs)
          if (packages.contains(p.package))
            for (final s in p.sites)
              if (!limits.any((l) => l.coversSite(s))) s,
      }.toList(),
    );

/// Installed social apps that have no limit yet.
List<String> unlimitedSocial(Set<String> installed, List<AppLimit> limits) => [
      for (final p in appPairs)
        if (p.social &&
            installed.contains(p.package) &&
            !limits.any((l) => l.coversApp(p.package)))
          p.package,
    ];
