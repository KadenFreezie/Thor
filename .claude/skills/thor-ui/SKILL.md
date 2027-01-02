---
name: thor-ui
description: "Thor's look, highlight, Back button, guide, left menu, motion and Settings rows. Use before changing a screen, a setting or how the remote moves."
---

# Screens
- The accent (Core/Accent.swift) changes only the highlight and the marker on the timeline,
  never the background.
- Guide: left opens the sections, in one of four ways (Core/SectionStyle.swift). Back closes them,
  then goes to the top, then to the menu.
- No LIVE label in the guide. The preview's quality stands after the channel's name.
- Back button: pages set model.stepPage and answer model.steps.
  MainView.back handles it.
- A text field must stay the same view while someone types: when the page around it is swapped, tvOS closes the keyboard.
- A list that scrolls needs room around its rows, or it cuts off the outline.
- Home goes from row to row: rowPage(), rowStack() and pageRow() in App/Components.swift. The page moves only
  when the highlight comes to another row. A button style that is new on such a page needs .tellsRow(focused), or the page won't scroll to it.
  The next row has to begin inside the ScrollView, or it can't say where it is: a short one hangs under the screen's edge, rowPage(below:).
  The test log says why it moved, in lines that begin with "Scroll:".
- Movies & TV doesn't use that: App/TitleRows.swift is a plain ScrollView that tvOS scrolls, with .viewAligned. Its height puts the cards of a row in place
  about in the middle, where tvOS wants them. Change the hero's height or a row's, and that has to be worked out again.
- An endless animation goes around its one effect, as in .animation(_) { $0.rotationEffect(...) }.
  withAnimation also takes along everything else that changes in that moment.
- How pages change, the highlight moves and icons move are each a choice (Core/Motion.swift). Everything that moves
  needs a still version, for when Animations is off or Reduce Motion is on.
- The left menu has six styles (MenuStyle in Core/Preferences.swift, Sidebar.swift). Closed, all but the
  strip leave nothing on screen: the highlight then enters through an unseen strip at the edge, the "door".
- Half of the icon's shield stands by Thor's name in the left menu (ShieldLook in Core/Preferences.swift,
  App/ThorShield.swift). Settings > Appearance > Left Menu previews each look.

# Settings
- Opens on nine tiles, three by three, with just a name (SettingsTiles.swift): keep it at nine.
  Everything visual goes under Appearance. What a row does is explained at the bottom of the page.
- A new setting needs its line in Core/Preferences.swift and one in init(from:) there, or it goes back to its default
  at every start. Then its row in SettingsView.swift, a line in Core/SettingsIndex.swift for the search,
  its value in SettingsTiles.swift, and docs/GUIDE.md. A new page needs its parent, for Back.
- Everything that moves is in Appearance > Animations, what opens and closes included. What is in the left menu,
  on Home or there at the start is in Menus and Home. How movies and episodes play is in Player.
- The invite for the Discord goes in Community in SettingsTiles.swift.

# Where
- App/SetupView.swift: the first start, with the shield as guide. model.needsSetup shows it, finishSetup ends it. account can be nil
  for good: Jellyfin alone is enough (model.ready). App/LoginView.swift: another TV login, from Settings.
- App/PhoneSetup.swift and Resources/setup.html: phone page
- App/Spotlight.swift: the big picture that goes on by itself, on Home (live games, then titles) and Discover (TitlesView with discover: true)
