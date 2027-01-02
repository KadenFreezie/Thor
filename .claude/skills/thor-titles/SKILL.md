---
name: thor-titles
description: "Thor's movies and TV shows: Jellyfin, Discover, lists, TMDB, a title's page, Trakt and Simkl. Use before changing any of these."
---

# Where
- App/TitlesView.swift and Core/TitleShelves.swift: the page with movies and TV shows. Its rows are in App/TitleRows.swift, the big picture in TitleHero.swift,
  a genre page's filters in TitleFilters.swift
- Core/TitleLists.swift and App/ListStore.swift: rows for Home and Discover from Trakt's public lists and from links the viewer adds.
  Thor asks such a link for its list of lists and for their titles, never for streams: that keeps it fit for the App Store. The links can hold keys.
- App/DetailView.swift and Core/TitleInfo.swift: a title's page. The provider's information first, then TMDB's where the build has a TMDB_KEY. The builds have
  none, and it stays that way: Thor is to earn money, which TMDB allows only with a written agreement. A key from the viewer was left out for the same reason.
- Core/Jellyfin.swift, App/JellyfinHome.swift and App/JellyfinRows.swift: the viewer's own Jellyfin server, whose movies and shows then stand in place
  of the provider's. The first asks the server, the second holds what it said and is app.jelly, the third signs in. Signed in per profile. Favorites and places
  are the server's and never go into Library. Pictures are noted as "jellyfin:...", because addresses can hold secrets. Name no particular server or add-on in public.
- App/SourcesScreen.swift: what such a server found for a title, to pick from. It is a PlayRequest with `choosing`, so it stands in the player's place and the
  player follows it there. Servers made of catalogs are asked for everything (JellyfinClient.CatalogAsk), and play the picked one once it was asked for by name.
- Core/Tracking.swift and App/Tracker.swift: Trakt and Simkl, for movies and episodes only. The player reports to
  app.tracker, which picks the moments to send. No client secret, ever. Keys stay on the Apple TV and out of backups.
