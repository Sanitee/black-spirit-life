/// PC NA/EU · 31 Dec 2026.
/// https://www.naeu.playblackdesert.com/en-US/News/Detail?groupContentNo=11049&countryType=en-US
abstract final class GukbapLab {
  static const enabled = true;
  static const sauce = "Auntie's Secret Paste";
  static const broth = 'Beef Stock';
  static const batchSauce = "Nadia Rowen's Special Sauce";
  // PC NA/EU identifiers cross-checked against the crafting formulas and both
  // regional markets. The two vendor items do not have market listings.
  static const bowlIds = {
    'Moodle Gukbap': 820856,
    'Dalbeol Gukbap': 820857,
    'Byeot County Gukbap': 820858,
    'Special: Moodle Gukbap': 821483,
    'Special: Dalbeol Gukbap': 821484,
    'Special: Byeot County Gukbap': 821485,
    'Bukpo Gukbap': 821489,
    'Yukjo Gukbap': 821490,
    'Unjongga Gukbap': 821491,
    'Special: Bukpo Gukbap': 821492,
    'Special: Yukjo Gukbap': 821493,
    'Special: Unjongga Gukbap': 821494,
  };
  static const shopIds = {broth: 821498, sauce: 821499};
  static const teachers = {
    'Moodle Gukbap': (
      id: 'npc:47207:1:location:0',
      name: 'Wolim',
      village: "Nampo's Moodle Village",
      energy: 200,
    ),
    'Dalbeol Gukbap': (
      id: 'npc:47243:1:location:0',
      name: 'Maksoon',
      village: 'Dalbeol Village',
      energy: 200,
    ),
    'Byeot County Gukbap': (
      id: 'npc:47276:1:location:0',
      name: 'Ahryung',
      village: 'Byeot County',
      energy: 200,
    ),
    'Bukpo Gukbap': (
      id: 'npc:47595:1:location:0',
      name: 'Yeongsim',
      village: 'Bukpo',
      energy: 200,
    ),
    'Yukjo Gukbap': (
      id: 'npc:47550:1:location:0',
      name: 'Gyehyang',
      village: 'Yukjo Street',
      energy: 200,
    ),
    'Unjongga Gukbap': (
      id: 'npc:47569:1:location:0',
      name: 'Mihyang',
      village: 'Unjongga Street',
      energy: 200,
    ),
  };

  // Names in the private preview differed from the regional localization.
  static const aliases = {
    "Jumo's Secret Sauce": sauce,
    'Beef Bone Broth': broth,
    'Unjong Gukbap': 'Unjongga Gukbap',
    'Special Moodle Gukbap': 'Special: Moodle Gukbap',
    'Special Dalbeol Gukbap': 'Special: Dalbeol Gukbap',
    'Special Byeot County Gukbap': 'Special: Byeot County Gukbap',
    'Special Bukpo Gukbap': 'Special: Bukpo Gukbap',
    'Special Yukjo Gukbap': 'Special: Yukjo Gukbap',
    'Special Unjong Gukbap': 'Special: Unjongga Gukbap',
  };

  static const _bases = [
    GukbapMeal('Moodle Gukbap', 'Breath', 1200, {
      'Rice Flour': 2,
      'Cooked Rice': 1,
      'Mineral Water': 1,
      'Garlic': 2,
      'Pork': 3,
    }),
    GukbapMeal('Dalbeol Gukbap', 'Strength', 450, {
      'Goosefoot Leaf': 2,
      'Cooked Rice': 1,
      'Mineral Water': 1,
      'Bracken': 2,
      'Red Pepper Powder': 3,
    }),
    GukbapMeal('Byeot County Gukbap', 'Health', 600, {
      'Napa Cabbage': 2,
      'Cooked Rice': 1,
      'Mineral Water': 1,
      'Radish': 2,
      'Pork': 2,
    }),
    GukbapMeal('Bukpo Gukbap', 'Breath', 90000, {
      'Cooked Rice': 1,
      'Napa Cabbage': 5,
      broth: 2,
      'Radish': 5,
      'Buckwheat Jelly': 5,
    }, advanced: true),
    GukbapMeal('Yukjo Gukbap', 'Strength', 90000, {
      'Cooked Rice': 1,
      'Napa Cabbage': 5,
      broth: 2,
      'Soybean Paste': 2,
      'Pork': 5,
    }, advanced: true),
    GukbapMeal('Unjongga Gukbap', 'Health', 45000, {
      'Cooked Rice': 1,
      'Napa Cabbage': 10,
      broth: 2,
      'Radish': 5,
      'Soy Sauce': 3,
    }, advanced: true),
  ];
  static final List<GukbapMeal> meals = List.unmodifiable([
    for (final advanced in [false, true])
      for (final special in [false, true])
        for (final meal in _bases)
          if (meal.advanced == advanced) special ? meal.upgrade() : meal,
  ]);
  static final _index = {
    for (final meal in meals) meal.name.toLowerCase(): meal,
    for (final meal in meals)
      for (final a in aliases.entries)
        if (a.value == meal.name) a.key.toLowerCase(): meal,
  };
  static GukbapMeal? find(String name) =>
      enabled && name.toLowerCase().contains('gukbap')
      ? _index[name.trim().toLowerCase()]
      : null;
}

final class GukbapMeal {
  const GukbapMeal(
    this.baseName,
    this.stat,
    this.xp,
    this.ingredients, {
    this.advanced = false,
    this.special = false,
  });
  final String baseName, stat;
  final int xp;
  final Map<String, int> ingredients;
  final bool advanced, special;
  String get name => special ? 'Special: $baseName' : baseName;
  String get method => special ? 'Simple Cooking' : 'Cooking';
  String get productionLabel => special
      ? method
      : advanced
      ? 'Cooking · Master 1'
      : 'Cooking · Artisan 1';
  String get benefit => switch (stat) {
    'Breath' => 'Max stamina',
    'Strength' => 'Weight limit',
    'Health' => 'Max HP and MP/WP/SP',
    _ => throw StateError('Unknown Fitness stat $stat'),
  };
  String get levels => advanced
      ? (special ? 'Lv. 51+' : 'Lv. 41+')
      : (special ? 'Lv. 30–40' : 'Lv. 1–40');
  GukbapMeal upgrade() => GukbapMeal(
    baseName,
    stat,
    advanced
        ? (stat == 'Health' ? 55000 : 110000)
        : (stat == 'Health' ? 6000 : 9000),
    Map.unmodifiable({baseName: 1, GukbapLab.sauce: advanced ? 2 : 1}),
    advanced: advanced,
    special: true,
  );
}
