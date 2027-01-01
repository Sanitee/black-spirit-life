part of 'exchange_catalog.dart';

// PC Manage Currency reward tables. Shakatu and Plump Coelacanth reviewed
// against the NA/EU notices on December 31, 2026.
// Each row is (reward item ID, currency cost, quantity, exchange allowance).

List<ExchangeRoute> _walletRoutes(
  int currencyId,
  List<(int, int, int, ExchangeLimit)> rewards,
) => [
  for (final (reward, cost, quantity, limit) in rewards)
    _route(
      currencyId == 44186 && reward == 16001
          ? 'hunter-black-stone'
          : 'wallet-$currencyId-$reward-$cost-$quantity',
      cost,
      reward,
      quantity,
      'Manage Currency',
      limit: limit,
    ),
];

List<ExchangeRoute> _hunterSealRoutes() => _walletRoutes(44186, [
  (
    4998,
    600,
    15,
    const ExchangeLimit.unconfirmed(),
  ), // Sharp Black Crystal Shard
  (
    4998,
    200,
    5,
    const ExchangeLimit.unconfirmed(),
  ), // Sharp Black Crystal Shard
  (4998, 40, 1, const ExchangeLimit.unconfirmed()), // Sharp Black Crystal Shard
  (
    4912,
    100,
    1,
    const ExchangeLimit.repeatable(),
  ), // Ultimate Weapon Reform Stone
  (
    4913,
    50,
    1,
    const ExchangeLimit.repeatable(),
  ), // Ultimate Armor Reform Stone
  (59882, 5, 1, const ExchangeLimit.repeatable()), // Ain Weapon Box
  (59883, 5, 1, const ExchangeLimit.repeatable()), // Seleth Weapon Box
  (44929, 5, 1, const ExchangeLimit.repeatable()), // Kalis Weapon Box
  (44928, 5, 1, const ExchangeLimit.repeatable()), // Bares Weapon Box
  (44930, 5, 1, const ExchangeLimit.repeatable()), // Yuria Weapon Box
  (59884, 5, 1, const ExchangeLimit.repeatable()), // Krea Weapon Box
  (59885, 5, 1, const ExchangeLimit.repeatable()), // Rosar Weapon Box
  (44931, 5, 1, const ExchangeLimit.repeatable()), // Offensive Sub-weapon Box
  (44932, 5, 1, const ExchangeLimit.repeatable()), // Accuracy Sub-weapon Box
  (44933, 5, 1, const ExchangeLimit.repeatable()), // Defensive Sub-weapon Box
  (59886, 5, 1, const ExchangeLimit.repeatable()), // Krea Sub-weapon Box
  (59887, 5, 1, const ExchangeLimit.repeatable()), // Rosar Sub-weapon Box
  (752023, 5, 10, const ExchangeLimit.repeatable()), // Mass of Pure Magic
  (16001, 3, 1, const ExchangeLimit.repeatable()), // Black Stone
]);

// The regional notice supplies no client ID. Keep this selector outside the
// positive ID range and exchangeItems. The stable string is the save key and
// stays unchanged when the client ID becomes available.
const _rareShakatu = 'wallet-shakatu-2027';
const _rareShakatuSource = ExchangeSource(
  '2027 Shakatu’s Seal · NA/EU',
  'https://www.naeu.playblackdesert.com/en-US/News/Detail?groupContentNo=11046&countryType=en-US',
);

ExchangeCurrency _rareShakatuWallet() {
  // Only reference a market item when its exact identity and grade match.
  ExchangeRoute item(int id, int cost, {int quantity = 1}) =>
      _route('$_rareShakatu-$id', cost, id, quantity, 'Manage Currency');
  ExchangeRoute choice(String key, String name, int cost, String artwork) =>
      ExchangeRoute(
        id: '$_rareShakatu-$key',
        inputCount: cost,
        rewards: [ExchangeReward.utility(name, utilityIconAsset: artwork)],
        location: 'Manage Currency',
      );

  return ExchangeCurrency(
    id: _rareShakatu,
    item: const ExchangeItem(
      id: -2027,
      name: "[Event] Rare Shakatu's Seal",
      iconAsset: 'assets/opportunities/items/shakatu-2027.png',
    ),
    sourceActivity: '2027 daily login rewards · Manage Currency',
    sources: const [_rareShakatuSource],
    routes: List.unmodifiable([
      item(45912, 5),
      choice(
        'scroll',
        'Choose Your Combat/Life Scroll Box',
        5,
        exchangeItems[1000138]!.iconAsset,
      ),
      item(760986, 5),
      item(1000245, 10),
      item(8010, 10, quantity: 20),
      item(1000339, 10),
      for (final id in [49742, 49743, 49744, 49745, 16709, 16710]) item(id, 15),
      // The regional notice says five. KR lists fifteen. Never infer the
      // spendable quantity from either price until verified in the client.
      _route(
        '$_rareShakatu-16711',
        5,
        16711,
        1,
        'Manage Currency',
        limit: const ExchangeLimit.unconfirmed(),
        requirements: const ['Check the Wind box cost before exchanging.'],
        sources: const [
          _rareShakatuSource,
          ExchangeSource(
            '2027 Shakatu’s Seal · KR',
            'https://www.kr.playblackdesert.com/ko-KR/News/Detail?groupContentNo=16792',
          ),
        ],
      ),
      item(757008, 20),
      item(51013, 20),
      item(49009, 20),
      item(752220, 30),
      item(44367, 50),
      choice(
        'dream-horse',
        'Choose Your Horse Emblem: Dream Horse Box',
        70,
        'assets/opportunities/items/dream-horse-box.png',
      ),
      for (final id in [705533, 705534, 705535, 705536])
        choice(
          'tet-$id',
          'TET (IV) ${exchangeItems[id]!.name}',
          80,
          exchangeItems[id]!.iconAsset,
        ),
      item(761351, 100),
      choice(
        'desert-star',
        '[Title] Desert Star',
        120,
        exchangeItems[1000246]!.iconAsset,
      ),
    ]),
  );
}

List<ExchangeCurrency> _walletCurrencies() => [
  _currency(
    id: 'wallet-890061',
    itemId: 890061,
    activity: "Deliver cooking boxes to an Imperial Crafting Delivery NPC.",
    sources: [
      const ExchangeSource(
        'Pearl Abyss PC notice',
        'https://www.naeu.playblackdesert.com/en-US/News/Detail?groupContentNo=10780',
      ),
    ],
    routes: _walletRoutes(890061, [
      (
        3743,
        500,
        1,
        const ExchangeLimit.repeatable(),
      ), // Supreme Cooking Utensil
      (
        766107,
        150,
        1,
        const ExchangeLimit.repeatable(),
      ), // Imperfect Lightstone of Flora
      (5861, 100, 1, const ExchangeLimit.repeatable()), // Sunset Dyed Wool
      (
        4992,
        75,
        1,
        const ExchangeLimit.repeatable(),
      ), // Black Essence: Cobelinus
      (9065, 25, 50, const ExchangeLimit.repeatable()), // Milk
      (9064, 25, 100, const ExchangeLimit.repeatable()), // Egg
    ]),
  ),
  _currency(
    id: 'wallet-890062',
    itemId: 890062,
    activity: "Deliver alchemy boxes to an Imperial Crafting Delivery NPC.",
    sources: [
      const ExchangeSource(
        'Pearl Abyss PC notice',
        'https://www.naeu.playblackdesert.com/en-US/News/Detail?groupContentNo=10780',
      ),
    ],
    routes: _walletRoutes(890062, [
      (
        4994,
        150,
        1,
        const ExchangeLimit.repeatable(),
      ), // Black Essence: Hystria
      (3744, 100, 1, const ExchangeLimit.repeatable()), // Supreme Alchemy Tool
      (
        766107,
        35,
        1,
        const ExchangeLimit.repeatable(),
      ), // Imperfect Lightstone of Flora
      (4918, 20, 1, const ExchangeLimit.repeatable()), // Magical Shard
      (5960, 1, 1, const ExchangeLimit.repeatable()), // Trace of Nature
    ]),
  ),
  _currency(
    id: 'wallet-890063',
    itemId: 890063,
    activity: "Deliver eligible fish to an Imperial Fishing Delivery NPC.",
    sources: [
      const ExchangeSource(
        'Pearl Abyss PC notice',
        'https://www.naeu.playblackdesert.com/en-US/News/Detail?groupContentNo=10780',
      ),
    ],
    routes: _walletRoutes(890063, [
      (44164, 35, 1, const ExchangeLimit.repeatable()), // Gold Key
      (
        766107,
        15,
        1,
        const ExchangeLimit.repeatable(),
      ), // Imperfect Lightstone of Flora
      (4995, 10, 1, const ExchangeLimit.repeatable()), // Black Essence: Carmae
      (4988, 10, 1, const ExchangeLimit.repeatable()), // Black Essence: Addis
      (50809, 3, 1, const ExchangeLimit.repeatable()), // Breezy Conch Seaweed
    ]),
  ),
  _currency(
    id: 'wallet-890064',
    itemId: 890064,
    activity:
        "Turn in eligible horses through Imperial Horse Delivery at a stable.",
    sources: [
      const ExchangeSource(
        'Pearl Abyss PC notice',
        'https://www.naeu.playblackdesert.com/en-US/News/Detail?groupContentNo=10780',
      ),
    ],
    routes: _walletRoutes(890064, [
      (
        890552,
        30,
        1,
        const ExchangeLimit.repeatable(),
      ), // Rare Courser Training Reward Box
      (
        757032,
        25,
        1,
        const ExchangeLimit.repeatable(),
      ), // Stonetail Wind's Meal
      (757030, 25, 1, const ExchangeLimit.repeatable()), // Stonetail Tonic
      (66191, 10, 1, const ExchangeLimit.repeatable()), // Powder of Ascension
      (4993, 3, 1, const ExchangeLimit.repeatable()), // Black Essence: Viper
      (50802, 1, 1, const ExchangeLimit.repeatable()), // Swaying Wind Shard
      (50803, 1, 1, const ExchangeLimit.repeatable()), // Rumbling Earth Shard
      (
        50006,
        1,
        1,
        const ExchangeLimit.repeatable(),
      ), // Registration: Light Brown Camel
      (
        50018,
        1,
        1,
        const ExchangeLimit.repeatable(),
      ), // Registration: Deep Brown Camel
    ]),
  ),
  _currency(
    id: 'wallet-890065',
    itemId: 890065,
    activity: "Send a worker to gather materials at a production node.",
    notes: const [
      "Professional Worker Contract Boxes are weekly exchanges. Check the remaining allowance in game.",
    ],
    sources: [
      const ExchangeSource(
        'Pearl Abyss PC notice',
        'https://www.naeu.playblackdesert.com/en-US/News/Detail?groupContentNo=10780',
      ),
    ],
    routes: _walletRoutes(890065, [
      (
        890524,
        70,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // [Velia] Professional Worker Contract Box
      (
        890525,
        70,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // [Heidel] Professional Worker Contract Box
      (
        890526,
        70,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // [Calpheon] Professional Worker Contract Box
      (
        890527,
        70,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // [Altinova] Professional Worker Contract Box
      (
        890528,
        70,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // [Grána] Professional Worker Contract Box
      (
        890529,
        70,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // [O'draxxia] Professional Worker Contract Box
      (
        890530,
        70,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // [Duvencrune] Professional Worker Contract Box
      (
        890531,
        70,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // [Eilton] Professional Worker Contract Box
      (
        890532,
        70,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // [Valencia] Professional Worker Contract Box
      (
        890533,
        70,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // [Yukjo Street] Professional Worker Contract Box
      (
        890534,
        70,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // [Moodle Village] Professional Worker Contract Box
      (
        890535,
        70,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // [Muzgar] Professional Worker Contract Box
      (
        890536,
        70,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // [Hakinza Sanctuary] Professional Worker Contract Box
      (
        890537,
        70,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // [Angavu Outpost] Professional Worker Contract Box
      (
        766107,
        500,
        1,
        const ExchangeLimit.repeatable(),
      ), // Imperfect Lightstone of Flora
      (
        890538,
        100,
        1,
        const ExchangeLimit.repeatable(),
      ), // [Velia] Worker Contract Box
      (
        890539,
        100,
        1,
        const ExchangeLimit.repeatable(),
      ), // [Heidel] Worker Contract Box
      (
        890540,
        100,
        1,
        const ExchangeLimit.repeatable(),
      ), // [Calpheon] Worker Contract Box
      (
        890541,
        100,
        1,
        const ExchangeLimit.repeatable(),
      ), // [Altinova] Worker Contract Box
      (
        890542,
        100,
        1,
        const ExchangeLimit.repeatable(),
      ), // [Grána] Worker Contract Box
      (
        890543,
        100,
        1,
        const ExchangeLimit.repeatable(),
      ), // [O'draxxia] Worker Contract Box
      (
        890544,
        100,
        1,
        const ExchangeLimit.repeatable(),
      ), // [Duvencrune] Worker Contract Box
      (
        890545,
        100,
        1,
        const ExchangeLimit.repeatable(),
      ), // [Eilton] Worker Contract Box
      (
        890546,
        100,
        1,
        const ExchangeLimit.repeatable(),
      ), // [Valencia] Worker Contract Box
      (
        890547,
        100,
        1,
        const ExchangeLimit.repeatable(),
      ), // [Yukjo Street] Worker Contract Box
      (
        890548,
        100,
        1,
        const ExchangeLimit.repeatable(),
      ), // [Moodle Village] Worker Contract Box
      (
        890549,
        100,
        1,
        const ExchangeLimit.repeatable(),
      ), // [Muzgar] Worker Contract Box
      (
        890550,
        100,
        1,
        const ExchangeLimit.repeatable(),
      ), // [Hakinza Sanctuary] Worker Contract Box
      (
        890551,
        100,
        1,
        const ExchangeLimit.repeatable(),
      ), // [Angavu Outpost] Worker Contract Box
    ]),
  ),
  _currency(
    id: 'wallet-890066',
    itemId: 890066,
    activity: "Defeat trade bandits while transporting trade goods.",
    sources: [
      const ExchangeSource(
        'Pearl Abyss PC notice',
        'https://www.naeu.playblackdesert.com/en-US/News/Detail?groupContentNo=10780',
      ),
    ],
    routes: _walletRoutes(890066, [
      (
        24634,
        50,
        1,
        const ExchangeLimit.repeatable(),
      ), // Ancient Slate Ornament
      (
        24213,
        50,
        1,
        const ExchangeLimit.repeatable(),
      ), // Ancient Artifact China
      (24841, 30, 1, const ExchangeLimit.repeatable()), // Ancient Kamel Statue
      (24214, 30, 1, const ExchangeLimit.repeatable()), // Ancient Artifact Pot
      (
        4990,
        20,
        1,
        const ExchangeLimit.repeatable(),
      ), // Black Essence: Black Spirit Crystal
      (4994, 20, 1, const ExchangeLimit.repeatable()), // Black Essence: Hystria
      (
        4992,
        20,
        1,
        const ExchangeLimit.repeatable(),
      ), // Black Essence: Cobelinus
      (4988, 20, 1, const ExchangeLimit.repeatable()), // Black Essence: Addis
      (4995, 20, 1, const ExchangeLimit.repeatable()), // Black Essence: Carmae
      (4993, 20, 1, const ExchangeLimit.repeatable()), // Black Essence: Viper
      (4991, 20, 1, const ExchangeLimit.repeatable()), // Black Essence: Harphia
    ]),
  ),
  _currency(
    id: 'wallet-890085',
    itemId: 890085,
    activity: "Earn Agris Gold Coins through activities in Edania.",
    notes: const [
      "Some rewards unlock with Edania progression. For identical offers, enter the combined number your family can still claim in Manage Currency.",
    ],
    routes: _walletRoutes(890085, [
      (
        289200,
        300,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // Advice of Valks (+300)
      (
        289150,
        220,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // Advice of Valks (+250)
      (
        821422,
        50,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // Twilight of the End - Earring
      (
        821423,
        50,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // Twilight of the End - Ring
      (821471, 10, 2, const ExchangeLimit.unconfirmed()), // Fusion Shard
      (821460, 10, 2, const ExchangeLimit.unconfirmed()), // Nev's Fragment
      (1411, 8, 2, const ExchangeLimit.unconfirmed()), // Perfume of Envy
      (1413, 8, 2, const ExchangeLimit.unconfirmed()), // Perfume of Tenacity
      (
        768160,
        8,
        25,
        const ExchangeLimit.unconfirmed(),
      ), // Sealed Black Magic Crystal
      (
        4998,
        8,
        15,
        const ExchangeLimit.unconfirmed(),
      ), // Sharp Black Crystal Shard
      (16080, 8, 30, const ExchangeLimit.unconfirmed()), // Cron Stone
      (821259, 5, 50, const ExchangeLimit.unconfirmed()), // Caphras Essence
      (
        289100,
        150,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // Advice of Valks (+200)
      (16080, 6, 20, const ExchangeLimit.unconfirmed()), // Cron Stone
      (
        4998,
        6,
        12,
        const ExchangeLimit.unconfirmed(),
      ), // Sharp Black Crystal Shard
      (821259, 4, 40, const ExchangeLimit.unconfirmed()), // Caphras Essence
      (
        768160,
        4,
        15,
        const ExchangeLimit.unconfirmed(),
      ), // Sealed Black Magic Crystal
      (821460, 5, 1, const ExchangeLimit.unconfirmed()), // Nev's Fragment
      (821471, 5, 1, const ExchangeLimit.unconfirmed()), // Fusion Shard
      (
        768160,
        4,
        12,
        const ExchangeLimit.unconfirmed(),
      ), // Sealed Black Magic Crystal
      (16080, 4, 12, const ExchangeLimit.unconfirmed()), // Cron Stone
      (1413, 4, 1, const ExchangeLimit.unconfirmed()), // Perfume of Tenacity
      (
        4998,
        4,
        8,
        const ExchangeLimit.unconfirmed(),
      ), // Sharp Black Crystal Shard
      (1411, 4, 1, const ExchangeLimit.unconfirmed()), // Perfume of Envy
      (821259, 3, 30, const ExchangeLimit.unconfirmed()), // Caphras Essence
      (
        768160,
        3,
        10,
        const ExchangeLimit.unconfirmed(),
      ), // Sealed Black Magic Crystal
      (16080, 3, 10, const ExchangeLimit.unconfirmed()), // Cron Stone
      (
        4998,
        3,
        6,
        const ExchangeLimit.unconfirmed(),
      ), // Sharp Black Crystal Shard
      (821259, 2, 20, const ExchangeLimit.unconfirmed()), // Caphras Essence
    ]),
  ),
  _currency(
    id: 'wallet-890076',
    itemId: 890076,
    activity:
        "Level a season character and claim rewards from the Season Pass.",
    routes: _walletRoutes(890076, [
      (
        860144,
        100,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // Advice of Valks (+250) Box
      (
        46895,
        80,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // Blessing of Old Moon Pack (15 Days)
      (
        860149,
        70,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // Advice of Valks (+200) Box
      (757008, 60, 1, const ExchangeLimit.unconfirmed()), // Mythical Censer
      (18423, 60, 1, const ExchangeLimit.unconfirmed()), // [Pet] Wizard Gosphy
      (
        890078,
        50,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // [Season] Special Support Box
      (
        56281,
        50,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // Choose Your Floramos Accessory Box
      (
        830127,
        50,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // Combat/Skill EXP Exchange Coupon
      (
        752220,
        50,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // Weapon Exchange Coupon Box
      (
        48213,
        50,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // [Event] Maid for Hire Box
      (48224, 50, 1, const ExchangeLimit.unconfirmed()), // Choose Your Pet Box
      (320107, 50, 5, const ExchangeLimit.unconfirmed()), // Theiah's Orb
      (
        890077,
        50,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // Patrigio's Pocket Watch Support Box
      (
        17413,
        50,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // Inventory +16 Expansion Coupon
      (
        612785,
        40,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // Crystal Restore Count Coupon (1 Time)
      (
        616410,
        30,
        3,
        const ExchangeLimit.unconfirmed(),
      ), // Choose Your Resplendent Storage Box
      (752530, 10, 50, const ExchangeLimit.unconfirmed()), // Atanis' Element
      (
        767172,
        20,
        1,
        const ExchangeLimit.repeatable(),
      ), // Memory Fragment Bundle
      (54031, 20, 10, const ExchangeLimit.repeatable()), // Laila's Petal
      (
        17572,
        10,
        3,
        const ExchangeLimit.repeatable(),
      ), // Item Collection Increase Scroll
      (16080, 1, 1, const ExchangeLimit.repeatable()), // Cron Stone
    ]),
  ),
  _currency(
    id: 'wallet-790694',
    itemId: 790694,
    activity:
        "Defeat monsters in eligible monster zones for Void Tainted Whispers.",
    routes: _walletRoutes(790694, [
      (
        8145,
        1,
        1,
        const ExchangeLimit.repeatable(),
      ), // Shard of the Furious Night
      (
        8146,
        1,
        1,
        const ExchangeLimit.repeatable(),
      ), // Shard of the Tearful Night
      (
        8147,
        1,
        1,
        const ExchangeLimit.repeatable(),
      ), // Shard of the Drained Night
      (
        8135,
        1,
        2,
        const ExchangeLimit.repeatable(),
      ), // Heart of the Arid Forest
      (4, 1, 1, const ExchangeLimit.repeatable()), // Gold Bar 100G
    ]),
  ),
  _currency(
    id: 'wallet-790778',
    itemId: 790778,
    activity: "Participate in the Blue Battlefield naval PvP activity.",
    routes: _walletRoutes(790778, [
      (
        761707,
        150,
        3,
        const ExchangeLimit.unconfirmed(),
      ), // Oquilla's Origin Stone
      (
        289200,
        150,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // Advice of Valks (+300)
      (
        289150,
        85,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // Advice of Valks (+250)
      (
        289100,
        50,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // Advice of Valks (+200)
      (
        289050,
        30,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // Advice of Valks (+150)
      (
        1000537,
        10,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // [Title] Galley Captain
      (
        1000538,
        10,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // [Title] Galley Boatswain
      (
        1000539,
        10,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // [Title] Galley Deckhand
      (1000540, 10, 1, const ExchangeLimit.unconfirmed()), // [Title] Valor
      (1000541, 10, 1, const ExchangeLimit.unconfirmed()), // [Title] Volante
      (1000542, 10, 1, const ExchangeLimit.unconfirmed()), // [Title] Balance
      (1000543, 10, 1, const ExchangeLimit.unconfirmed()), // [Title] Advance
      (1000544, 10, 1, const ExchangeLimit.unconfirmed()), // [Title] Panokseon
      (
        761708,
        30,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // Deep Sea Crystal Box
      (16080, 20, 300, const ExchangeLimit.unconfirmed()), // Cron Stone
      (
        761907,
        5,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // Bundle of 1,000 Crow Coins
      (
        17572,
        5,
        5,
        const ExchangeLimit.unconfirmed(),
      ), // Item Collection Increase Scroll
      (
        65286,
        5,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // Torn Treasure Map Piece Box
      (
        761908,
        3,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // Bundle of 500 Crow Coins
      (
        768064,
        3,
        3,
        const ExchangeLimit.unconfirmed(),
      ), // Secret Book of Florin
      (8010, 2, 1, const ExchangeLimit.unconfirmed()), // Oquilla's Flower
      (45124, 10, 1, const ExchangeLimit.repeatable()), // Gold Bar Box
      (756001, 1, 25, const ExchangeLimit.repeatable()), // Tidal Black Stone
      (8023, 1, 1, const ExchangeLimit.repeatable()), // Starlight Hardener
      (8024, 1, 1, const ExchangeLimit.repeatable()), // Starlight Emulsifier
      (59329, 1, 2, const ExchangeLimit.repeatable()), // Ravinia's Moss Remover
    ]),
  ),
  _currency(
    id: 'wallet-761976',
    itemId: 761976,
    activity: "Complete Olvia Academy weekly quests or Abyssal Echoes.",
    routes: _walletRoutes(761976, [
      (
        767243,
        90,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // Choose Your Rare Hammer Box
      (767291, 90, 1, const ExchangeLimit.unconfirmed()), // Obsidian Hammer
      (
        289150,
        70,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // Advice of Valks (+250)
      (
        289100,
        60,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // Advice of Valks (+200)
      (
        790695,
        60,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // [Academy] Choose Your Adventurer's Life Starter Box
      (757008, 50, 1, const ExchangeLimit.unconfirmed()), // Mythical Censer
      (
        15677,
        50,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // Rebellious Spirit Crystal
      (1000249, 40, 1, const ExchangeLimit.unconfirmed()), // Cup Crafting Box
      (
        767079,
        20,
        5,
        const ExchangeLimit.unconfirmed(),
      ), // Embers of the Primordial
      (44475, 20, 10, const ExchangeLimit.unconfirmed()), // Embers of Despair
      (44498, 20, 10, const ExchangeLimit.unconfirmed()), // Embers of Frost
      (65318, 20, 10, const ExchangeLimit.unconfirmed()), // Embers of Resonance
      (65267, 20, 50, const ExchangeLimit.unconfirmed()), // Embers of Hongik
      (721003, 20, 300, const ExchangeLimit.unconfirmed()), // Caphras Stone
      (
        761801,
        10,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // Desperate Crystal of Origin
      (820979, 10, 10, const ExchangeLimit.unconfirmed()), // Essence of Dawn
      (
        4998,
        10,
        50,
        const ExchangeLimit.unconfirmed(),
      ), // Sharp Black Crystal Shard
      (5000, 10, 100, const ExchangeLimit.unconfirmed()), // Black Gem
      (752530, 5, 6, const ExchangeLimit.unconfirmed()), // Atanis' Element
      (752023, 5, 10, const ExchangeLimit.unconfirmed()), // Mass of Pure Magic
      (
        45162,
        1,
        1,
        const ExchangeLimit.repeatable(),
      ), // Old Moon Alchemy Catalyst
      (16080, 1, 1, const ExchangeLimit.repeatable()), // Cron Stone
      (3, 1, 3, const ExchangeLimit.repeatable()), // Gold Bar 10G
    ]),
  ),
  _currency(
    id: 'wallet-1000243',
    itemId: 1000243,
    activity: '2026 login rewards · Still exchangeable in Manage Currency',
    sources: const [
      ExchangeSource(
        'Resplendent Shakatu’s Seal · NA/EU',
        'https://www.naeu.playblackdesert.com/en-US/News/Detail?groupContentNo=10916&countryType=en-US',
      ),
      ExchangeSource(
        'December daily login rewards',
        'https://www.naeu.playblackdesert.com/en-US/News/Detail?groupContentNo=10862',
      ),
    ],
    routes: _walletRoutes(1000243, [
      (
        1000246,
        120,
        1,
        const ExchangeLimit.repeatable(),
      ), // [Title] Desert Night
      (
        289250,
        100,
        1,
        const ExchangeLimit.repeatable(),
      ), // Advice of Valks (+350)
      (
        761351,
        60,
        1,
        const ExchangeLimit.repeatable(),
      ), // Chiro's Epheria Carrack Ship Equipment Selection Box
      (705533, 50, 1, const ExchangeLimit.repeatable()), // Preonne Necklace
      (705534, 50, 1, const ExchangeLimit.repeatable()), // Preonne Earring
      (705535, 50, 1, const ExchangeLimit.repeatable()), // Preonne Ring
      (705536, 50, 1, const ExchangeLimit.repeatable()), // Preonne Belt
      (
        752220,
        40,
        1,
        const ExchangeLimit.repeatable(),
      ), // Weapon Exchange Coupon Box
      (44367, 30, 1, const ExchangeLimit.repeatable()), // Garmoth's Horn
      (
        16709,
        20,
        1,
        const ExchangeLimit.repeatable(),
      ), // Choose Your Krogdalo's Horse Gear Box - Earth
      (
        16710,
        20,
        1,
        const ExchangeLimit.repeatable(),
      ), // Choose Your Krogdalo's Horse Gear Box - Sea
      (
        16711,
        20,
        1,
        const ExchangeLimit.repeatable(),
      ), // Choose Your Krogdalo's Horse Gear Box - Wind
      (
        49742,
        20,
        1,
        const ExchangeLimit.repeatable(),
      ), // Epheria Carrack: Toro Cannon
      (
        49743,
        20,
        1,
        const ExchangeLimit.repeatable(),
      ), // Epheria Carrack: Toro Sail
      (
        49744,
        20,
        1,
        const ExchangeLimit.repeatable(),
      ), // Epheria Carrack: Toro Figurehead
      (
        49745,
        20,
        1,
        const ExchangeLimit.repeatable(),
      ), // Epheria Carrack: Toro Plating
      (757008, 20, 1, const ExchangeLimit.repeatable()), // Mythical Censer
      (
        51013,
        20,
        1,
        const ExchangeLimit.repeatable(),
      ), // Wagon Registration: Forest Path Wagon
      (
        49009,
        20,
        1,
        const ExchangeLimit.repeatable(),
      ), // Ship License: Epheria Frigate
      (
        49011,
        10,
        1,
        const ExchangeLimit.repeatable(),
      ), // Ship License: Epheria Sailboat
      (752530, 10, 100, const ExchangeLimit.repeatable()), // Atanis' Element
      (
        1000245,
        10,
        1,
        const ExchangeLimit.repeatable(),
      ), // [Event] Shiny Gold Bar Box
      (
        50152,
        10,
        1,
        const ExchangeLimit.repeatable(),
      ), // Horse Emblem: Tier 8 Golden Horse
      (8010, 10, 20, const ExchangeLimit.repeatable()), // Oquilla's Flower
    ]),
  ),
  _rareShakatuWallet(),
  _currency(
    id: 'wallet-767703',
    itemId: 767703,
    activity: "Place in the weekly fishing contest and open a rank reward box.",
    routes: _walletRoutes(767703, [
      (767899, 20, 1, const ExchangeLimit.unconfirmed()), // [Title] Fisher
      (
        31535,
        10,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // Pink Dolphin Sculpture
      (31536, 10, 1, const ExchangeLimit.unconfirmed()), // Migaloo Sculpture
      (4, 1, 1, const ExchangeLimit.repeatable()), // Gold Bar 100G
    ]),
  ),
  _currency(
    id: 'wallet-761098',
    itemId: 761098,
    activity:
        "Defeat Bulgasal in Black Shrine’s Hwanghae party Boss Blitz for weekly rewards.",
    sources: [
      const ExchangeSource(
        'Pearl Abyss PC notice',
        'https://www.naeu.playblackdesert.com/en-US/News/Detail?groupContentNo=10869',
      ),
    ],
    routes: _walletRoutes(761098, [
      (761115, 20, 1, const ExchangeLimit.unconfirmed()), // [Title] Fe-nominal
      (
        761116,
        10,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // [Title] Pumpin' Iron
      (
        767119,
        10,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // 1 Bulgasal Emoji (Permanent)
      (
        761117,
        1,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // [Title] Iron Deficient
      (44195, 1, 1, const ExchangeLimit.repeatable()), // Memory Fragment
      (16080, 1, 1, const ExchangeLimit.repeatable()), // Cron Stone
      (721003, 1, 1, const ExchangeLimit.repeatable()), // Caphras Stone
    ]),
  ),
  _currency(
    id: 'wallet-761100',
    itemId: 761100,
    activity:
        "Defeat Jigwi in Black Shrine’s Hwanghae party Boss Blitz for weekly rewards.",
    sources: [
      const ExchangeSource(
        'Pearl Abyss PC notice',
        'https://www.naeu.playblackdesert.com/en-US/News/Detail?groupContentNo=10869',
      ),
    ],
    routes: _walletRoutes(761100, [
      (
        761118,
        20,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // [Title] Gettin' Jigwi Wit It
      (
        761119,
        10,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // [Title] The Jigwi's Up!
      (
        767116,
        10,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // 1 Jigwi Emoji (Permanent)
      (
        761120,
        1,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // [Title] Played with Fire
      (44195, 1, 1, const ExchangeLimit.repeatable()), // Memory Fragment
      (16080, 1, 1, const ExchangeLimit.repeatable()), // Cron Stone
      (721003, 1, 1, const ExchangeLimit.repeatable()), // Caphras Stone
    ]),
  ),
  _currency(
    id: 'wallet-761103',
    itemId: 761103,
    activity:
        "Defeat Blue-clad Youth in Black Shrine’s Hwanghae party Boss Blitz for weekly rewards.",
    sources: [
      const ExchangeSource(
        'Pearl Abyss PC notice',
        'https://www.naeu.playblackdesert.com/en-US/News/Detail?groupContentNo=10869',
      ),
    ],
    routes: _walletRoutes(761103, [
      (
        761121,
        20,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // [Title] That's Not How It's Done
      (761122, 10, 1, const ExchangeLimit.unconfirmed()), // [Title] 10 Outta 10
      (
        767117,
        10,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // 1 Blue-clad Youth Emoji (Permanent)
      (
        761123,
        1,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // [Title] Sorry, My Friends
      (44195, 1, 1, const ExchangeLimit.repeatable()), // Memory Fragment
      (16080, 1, 1, const ExchangeLimit.repeatable()), // Cron Stone
      (721003, 1, 1, const ExchangeLimit.repeatable()), // Caphras Stone
    ]),
  ),
  _currency(
    id: 'wallet-761104',
    itemId: 761104,
    activity:
        "Defeat Uturi in Black Shrine’s Hwanghae party Boss Blitz for weekly rewards.",
    sources: [
      const ExchangeSource(
        'Pearl Abyss PC notice',
        'https://www.naeu.playblackdesert.com/en-US/News/Detail?groupContentNo=10869',
      ),
    ],
    routes: _walletRoutes(761104, [
      (
        761124,
        20,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // [Title] Un-bean-ievable Weapon
      (761125, 10, 1, const ExchangeLimit.unconfirmed()), // [Title] Uturi-turi!
      (
        767118,
        10,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // 1 Uturi Emoji (Permanent)
      (
        761126,
        1,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // [Title] You Bean What You Soy
      (44195, 1, 1, const ExchangeLimit.repeatable()), // Memory Fragment
      (16080, 1, 1, const ExchangeLimit.repeatable()), // Cron Stone
      (721003, 1, 1, const ExchangeLimit.repeatable()), // Caphras Stone
    ]),
  ),
  _currency(
    id: 'wallet-761099',
    itemId: 761099,
    activity:
        "Defeat Dark Bonghwang in Black Shrine’s Hwanghae party Boss Blitz for weekly rewards.",
    sources: [
      const ExchangeSource(
        'Pearl Abyss PC notice',
        'https://www.naeu.playblackdesert.com/en-US/News/Detail?groupContentNo=10869',
      ),
    ],
    routes: _walletRoutes(761099, [
      (761127, 20, 1, const ExchangeLimit.unconfirmed()), // [Title] Bonghwang
      (
        761128,
        10,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // [Title] Just Keep Flappin'
      (
        767123,
        10,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // 1 Dark Bonghwang Emoji (Permanent)
      (820970, 5, 1, const ExchangeLimit.unconfirmed()), // Blood-red Fire Aura
      (
        761129,
        1,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // [Title] Up in the Sky, Look! It's a Bird?
      (44195, 1, 1, const ExchangeLimit.repeatable()), // Memory Fragment
      (16080, 1, 1, const ExchangeLimit.repeatable()), // Cron Stone
      (721003, 1, 1, const ExchangeLimit.repeatable()), // Caphras Stone
    ]),
  ),
  _currency(
    id: 'wallet-761102',
    itemId: 761102,
    activity:
        "Defeat Deposed Crown Prince in Black Shrine’s Hwanghae party Boss Blitz for weekly rewards.",
    sources: [
      const ExchangeSource(
        'Pearl Abyss PC notice',
        'https://www.naeu.playblackdesert.com/en-US/News/Detail?groupContentNo=10869',
      ),
    ],
    routes: _walletRoutes(761102, [
      (
        761130,
        20,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // [Title] Deposed Crown Prince
      (761131, 15, 1, const ExchangeLimit.unconfirmed()), // [Title] Full Moon
      (
        761132,
        10,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // [Title] Lunar Eclipse
      (
        767122,
        10,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // 1 Deposed Crown Prince Emoji (Permanent)
      (
        761133,
        3,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // [Title] Can't Wane to Be King
      (820971, 3, 1, const ExchangeLimit.unconfirmed()), // Gentle Moon Aura
      (
        761134,
        1,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // [Title] Goodnight Moon
      (44195, 1, 1, const ExchangeLimit.repeatable()), // Memory Fragment
      (16080, 1, 1, const ExchangeLimit.repeatable()), // Cron Stone
      (721003, 1, 1, const ExchangeLimit.repeatable()), // Caphras Stone
    ]),
  ),
  _currency(
    id: 'wallet-761105',
    itemId: 761105,
    activity:
        "Defeat Bihyung in Black Shrine’s Hwanghae party Boss Blitz for weekly rewards.",
    sources: [
      const ExchangeSource(
        'Pearl Abyss PC notice',
        'https://www.naeu.playblackdesert.com/en-US/News/Detail?groupContentNo=10869',
      ),
    ],
    routes: _walletRoutes(761105, [
      (
        761136,
        20,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // [Title] Bihyung, M.D.
      (
        761135,
        10,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // [Title] Bihyung-over
      (
        767120,
        10,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // 1 Bihyung Emoji (Permanent)
      (
        761137,
        1,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // [Title] Heal and Scab
      (44195, 1, 1, const ExchangeLimit.repeatable()), // Memory Fragment
      (16080, 1, 1, const ExchangeLimit.repeatable()), // Cron Stone
      (721003, 1, 1, const ExchangeLimit.repeatable()), // Caphras Stone
    ]),
  ),
  _currency(
    id: 'wallet-761066',
    itemId: 761066,
    activity: "Complete Third Legion missions during War of the Roses (PvP).",
    routes: _walletRoutes(761066, [
      (761014, 50, 1, const ExchangeLimit.repeatable()), // Blazing Loot Box
      (3013, 20, 1, const ExchangeLimit.repeatable()), // Imp Boss's Knife
      (820022, 10, 1, const ExchangeLimit.repeatable()), // Sturdy Forest Tread
      (
        1178,
        10,
        1,
        const ExchangeLimit.repeatable(),
      ), // Corrupt Oil of Immortality
      (734, 8, 1, const ExchangeLimit.repeatable()), // Perfume of Courage
      (721003, 2, 5, const ExchangeLimit.repeatable()), // Caphras Stone
      (45026, 1, 1, const ExchangeLimit.repeatable()), // Marni's Unstable Fuel
    ]),
  ),
  _currency(
    id: 'wallet-752682',
    itemId: 752682,
    activity: "Old seal conversions. Spend your balance in Manage Currency.",
    notes: const [
      "December 3 maintenance already converted old Golden Seals. Enter the balance shown in Manage Currency.",
    ],
    sources: [
      const ExchangeSource(
        'Pearl Abyss PC notice',
        'https://www.naeu.playblackdesert.com/en-US/News/Detail?groupContentNo=10874',
      ),
    ],
    routes: _walletRoutes(752682, [
      (
        45026,
        1000,
        1,
        const ExchangeLimit.repeatable(),
      ), // Marni's Unstable Fuel
      (
        50815,
        500,
        1,
        const ExchangeLimit.repeatable(),
      ), // Brilliant Crimson Fire Flower
      (50816, 500, 1, const ExchangeLimit.repeatable()), // Fruit of Yianaros
      (
        50817,
        500,
        1,
        const ExchangeLimit.repeatable(),
      ), // Mysterious Blue Conch
      (9768, 500, 1, const ExchangeLimit.repeatable()), // Garmoth's Scale
      (
        45162,
        350,
        1,
        const ExchangeLimit.repeatable(),
      ), // Old Moon Alchemy Catalyst
      (16080, 300, 1, const ExchangeLimit.repeatable()), // Cron Stone
      (4999, 150, 1, const ExchangeLimit.repeatable()), // Black Gem Fragment
      (3, 100, 1, const ExchangeLimit.repeatable()), // Gold Bar 10G
      (5651, 1, 1, const ExchangeLimit.repeatable()), // Fairy Powder
    ]),
  ),
  _currency(
    id: 'wallet-761018',
    itemId: 761018,
    activity: "Defeat eligible world bosses or earn Node War rewards.",
    routes: _walletRoutes(761018, [
      (11653, 100, 1, const ExchangeLimit.repeatable()), // Deboreka Necklace
      (12276, 100, 1, const ExchangeLimit.repeatable()), // Deboreka Belt
      (11882, 100, 1, const ExchangeLimit.repeatable()), // Deboreka Earring
      (12094, 100, 1, const ExchangeLimit.repeatable()), // Deboreka Ring
    ]),
  ),
  _currency(
    id: 'wallet-768923',
    itemId: 768923,
    activity:
        "Fish in designated waters near Velia, Heidel, Altinova, Valencia, Grána or Duvencrune.",
    sources: const [
      ExchangeSource(
        'Plump Coelacanth · NA/EU',
        'https://www.naeu.playblackdesert.com/en-US/News/Detail?groupContentNo=10477&countryType=en-US',
      ),
    ],
    routes: _walletRoutes(768923, [
      (
        17859,
        50,
        1,
        const ExchangeLimit.oncePerFamily(),
      ), // Advice of Valks (+60)
      (
        830050,
        25,
        1,
        const ExchangeLimit.oncePerFamily(),
      ), // [Event] Choose Your Concentrated Boss Crystal Box
      (
        721096,
        25,
        7,
        const ExchangeLimit.family(3),
      ), // Dreamy Crystal of Balance
      (
        760990,
        20,
        1,
        const ExchangeLimit.family(3),
      ), // Tuvala Weapon Exchange Coupon Box
      (
        752189,
        20,
        1,
        const ExchangeLimit.weekly(1),
      ), // [Event] Courser Training Box
      (
        16259,
        12,
        1,
        const ExchangeLimit.weekly(1),
      ), // [Event] Enhancement Help Kit I
      (
        750708,
        10,
        5,
        const ExchangeLimit.weekly(1),
      ), // Combat & Skill EXP 300% Scroll (60 min)
      (17839, 7, 1, const ExchangeLimit.weekly(1)), // Advice of Valks (+40)
      (44350, 4, 5, const ExchangeLimit.weekly(1)), // Yona's Fragment
      (4918, 3, 5, const ExchangeLimit.weekly(1)), // Magical Shard
      (752023, 3, 5, const ExchangeLimit.weekly(1)), // Mass of Pure Magic
      (4, 100, 5, const ExchangeLimit.repeatable()), // Gold Bar 100G
      (3, 10, 5, const ExchangeLimit.repeatable()), // Gold Bar 10G
      (2, 1, 5, const ExchangeLimit.repeatable()), // Gold Bar 1G
    ]),
  ),
  _currency(
    id: 'wallet-757183',
    itemId: 757183,
    activity: "Complete Atoraxxion weekly quests.",
    routes: _walletRoutes(757183, [
      (
        752220,
        1000,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // Weapon Exchange Coupon Box
      (
        761801,
        5,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // Desperate Crystal of Origin
      (
        289050,
        500,
        1,
        const ExchangeLimit.repeatable(),
      ), // Advice of Valks (+150)
      (
        17899,
        200,
        1,
        const ExchangeLimit.repeatable(),
      ), // Advice of Valks (+100)
      (17849, 10, 1, const ExchangeLimit.repeatable()), // Advice of Valks (+50)
      (
        15628,
        10,
        1,
        const ExchangeLimit.repeatable(),
      ), // Black Magic Crystal - Harphia
      (
        15629,
        10,
        1,
        const ExchangeLimit.repeatable(),
      ), // Black Magic Crystal - Cobelinus
      (
        15630,
        10,
        1,
        const ExchangeLimit.repeatable(),
      ), // Black Magic Crystal - Viper
      (
        15631,
        10,
        1,
        const ExchangeLimit.repeatable(),
      ), // Black Magic Crystal - Hystria
      (
        15632,
        10,
        1,
        const ExchangeLimit.repeatable(),
      ), // Black Magic Crystal - Carmae
      (
        15650,
        10,
        1,
        const ExchangeLimit.repeatable(),
      ), // Black Magic Crystal - Addis
      (44195, 10, 20, const ExchangeLimit.repeatable()), // Memory Fragment
      (752023, 10, 20, const ExchangeLimit.repeatable()), // Mass of Pure Magic
      (17839, 5, 1, const ExchangeLimit.repeatable()), // Advice of Valks (+40)
      (44195, 1, 2, const ExchangeLimit.repeatable()), // Memory Fragment
      (752023, 1, 2, const ExchangeLimit.repeatable()), // Mass of Pure Magic
    ]),
  ),
  _currency(
    id: 'wallet-56335',
    itemId: 56335,
    activity: "Complete Golden Pig Cave Subjugation.",
    routes: _walletRoutes(56335, [
      (
        15265,
        9,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // BON Dawn Crystal - Black Spirit's Rage
      (
        15268,
        9,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // BON Dawn Crystal - Accuracy
      (
        15271,
        9,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // BON Dawn Crystal - Damage Reduction
      (
        15274,
        9,
        1,
        const ExchangeLimit.unconfirmed(),
      ), // BON Dawn Crystal - Evasion
      (820979, 1, 1, const ExchangeLimit.repeatable()), // Essence of Dawn
      (
        820980,
        1,
        1,
        const ExchangeLimit.repeatable(),
      ), // Essence of Dawn - Black Spirit's Rage
      (
        820981,
        1,
        1,
        const ExchangeLimit.repeatable(),
      ), // Essence of Dawn - Accuracy
      (
        820982,
        1,
        1,
        const ExchangeLimit.repeatable(),
      ), // Essence of Dawn - Damage Reduction
      (
        820983,
        1,
        1,
        const ExchangeLimit.repeatable(),
      ), // Essence of Dawn - Evasion
    ]),
  ),
];

const _walletItems = <int, ExchangeItem>{
  2: ExchangeItem(
    id: 2,
    name: "Gold Bar 1G",
    iconAsset: 'assets/opportunities/items/2.webp',
    vendorSellPrice: 100000,
  ),
  796: ExchangeItem(
    id: 796,
    name: "Celerity Draught",
    iconAsset: 'assets/opportunities/items/796.webp',
    marketable: true,
    vendorSellPrice: 144936,
  ),
  1411: ExchangeItem(
    id: 1411,
    name: "Perfume of Envy",
    iconAsset: 'assets/opportunities/items/1411.webp',
    marketable: true,
    vendorSellPrice: 198500,
  ),
  1413: ExchangeItem(
    id: 1413,
    name: "Perfume of Tenacity",
    iconAsset: 'assets/opportunities/items/1413.webp',
    marketable: true,
    vendorSellPrice: 289800,
  ),
  1904: ExchangeItem(
    id: 1904,
    name: "[Dance] Same Hip, Diff Hop",
    iconAsset: 'assets/opportunities/items/1904.webp',
  ),
  1905: ExchangeItem(
    id: 1905,
    name: "[Dance] To Your Own Beat!",
    iconAsset: 'assets/opportunities/items/1905.webp',
  ),
  1906: ExchangeItem(
    id: 1906,
    name: "[Dance] Pikki Pikki!",
    iconAsset: 'assets/opportunities/items/1906.webp',
  ),
  1907: ExchangeItem(
    id: 1907,
    name: "[Dance] Flamenco",
    iconAsset: 'assets/opportunities/items/1907.webp',
  ),
  1908: ExchangeItem(
    id: 1908,
    name: "[Dance] Together Now!",
    iconAsset: 'assets/opportunities/items/1908.webp',
  ),
  1909: ExchangeItem(
    id: 1909,
    name: "[Dance] Do the Twist",
    iconAsset: 'assets/opportunities/items/1909.webp',
  ),
  1952: ExchangeItem(
    id: 1952,
    name: "[Social Action] Behold Me!",
    iconAsset: 'assets/opportunities/items/1952.webp',
  ),
  1953: ExchangeItem(
    id: 1953,
    name: "[Social Action] Petal Power",
    iconAsset: 'assets/opportunities/items/1953.webp',
  ),
  1954: ExchangeItem(
    id: 1954,
    name: "[Social Action] Ta-da!",
    iconAsset: 'assets/opportunities/items/1954.webp',
  ),
  1955: ExchangeItem(
    id: 1955,
    name: "[Social Action] Too Easy",
    iconAsset: 'assets/opportunities/items/1955.webp',
  ),
  1956: ExchangeItem(
    id: 1956,
    name: "[Social Action] Say My Name",
    iconAsset: 'assets/opportunities/items/1956.webp',
  ),
  3007: ExchangeItem(
    id: 3007,
    name: "Goblin Chief Helmet",
    iconAsset: 'assets/opportunities/items/3007.webp',
    marketable: true,
    vendorSellPrice: 41388,
  ),
  3013: ExchangeItem(
    id: 3013,
    name: "Imp Boss's Knife",
    iconAsset: 'assets/opportunities/items/3013.webp',
    marketable: true,
    vendorSellPrice: 35673,
  ),
  3040: ExchangeItem(
    id: 3040,
    name: "Muskan's Bloody Steel Helmet",
    iconAsset: 'assets/opportunities/items/3040.webp',
    marketable: true,
    vendorSellPrice: 38850,
  ),
  3042: ExchangeItem(
    id: 3042,
    name: "Khalk's Wings",
    iconAsset: 'assets/opportunities/items/3042.webp',
    marketable: true,
    vendorSellPrice: 38850,
  ),
  4912: ExchangeItem(
    id: 4912,
    name: "Ultimate Weapon Reform Stone",
    iconAsset: 'assets/opportunities/items/4912.webp',
    marketable: true,
    vendorSellPrice: 440000,
  ),
  4913: ExchangeItem(
    id: 4913,
    name: "Ultimate Armor Reform Stone",
    iconAsset: 'assets/opportunities/items/4913.webp',
    marketable: true,
    vendorSellPrice: 300000,
  ),
  4987: ExchangeItem(
    id: 4987,
    name: "Concentrated Magical Black Gem",
    iconAsset: 'assets/opportunities/items/4987.webp',
    marketable: true,
    vendorSellPrice: 100000,
  ),
  4990: ExchangeItem(
    id: 4990,
    name: "Black Essence: Black Spirit Crystal",
    iconAsset: 'assets/opportunities/items/4990.webp',
    marketable: true,
  ),
  4991: ExchangeItem(
    id: 4991,
    name: "Black Essence: Harphia",
    iconAsset: 'assets/opportunities/items/4991.webp',
    marketable: true,
  ),
  5000: ExchangeItem(
    id: 5000,
    name: "Black Gem",
    iconAsset: 'assets/opportunities/items/5000.webp',
    marketable: true,
    vendorSellPrice: 50000,
  ),
  5651: ExchangeItem(
    id: 5651,
    name: "Fairy Powder",
    iconAsset: 'assets/opportunities/items/5651.webp',
    vendorSellPrice: 10000,
  ),
  8010: ExchangeItem(
    id: 8010,
    name: "Oquilla's Flower",
    iconAsset: 'assets/opportunities/items/8010.webp',
    marketable: true,
    vendorSellPrice: 1,
  ),
  8023: ExchangeItem(
    id: 8023,
    name: "Starlight Hardener",
    iconAsset: 'assets/opportunities/items/8023.webp',
    vendorSellPrice: 5,
  ),
  8024: ExchangeItem(
    id: 8024,
    name: "Starlight Emulsifier",
    iconAsset: 'assets/opportunities/items/8024.webp',
    marketable: true,
    vendorSellPrice: 5,
  ),
  8135: ExchangeItem(
    id: 8135,
    name: "Heart of the Arid Forest",
    iconAsset: 'assets/opportunities/items/8135.webp',
    marketable: true,
    vendorSellPrice: 100000,
  ),
  8145: ExchangeItem(
    id: 8145,
    name: "Shard of the Furious Night",
    iconAsset: 'assets/opportunities/items/8145.webp',
    marketable: true,
    vendorSellPrice: 100000,
  ),
  8146: ExchangeItem(
    id: 8146,
    name: "Shard of the Tearful Night",
    iconAsset: 'assets/opportunities/items/8146.webp',
    marketable: true,
    vendorSellPrice: 100000,
  ),
  8147: ExchangeItem(
    id: 8147,
    name: "Shard of the Drained Night",
    iconAsset: 'assets/opportunities/items/8147.webp',
    marketable: true,
    vendorSellPrice: 100000,
  ),
  8148: ExchangeItem(
    id: 8148,
    name: "Cup of a Lonely Cloud",
    iconAsset: 'assets/opportunities/items/8148.webp',
    marketable: true,
  ),
  8149: ExchangeItem(
    id: 8149,
    name: "Cup of Dwindling Starlight",
    iconAsset: 'assets/opportunities/items/8149.webp',
    marketable: true,
  ),
  8181: ExchangeItem(
    id: 8181,
    name: "Cup of Lone Tide",
    iconAsset: 'assets/opportunities/items/8181.webp',
    marketable: true,
  ),
  8182: ExchangeItem(
    id: 8182,
    name: "Cup of Tragic Nightfall",
    iconAsset: 'assets/opportunities/items/8182.webp',
    marketable: true,
  ),
  8417: ExchangeItem(
    id: 8417,
    name: "Cup of Earth's Sorrows",
    iconAsset: 'assets/opportunities/items/8417.webp',
    marketable: true,
  ),
  8917: ExchangeItem(
    id: 8917,
    name: "Contained Boss Aura",
    iconAsset: 'assets/opportunities/items/8917.webp',
    marketable: true,
    vendorSellPrice: 2000000,
  ),
  9643: ExchangeItem(
    id: 9643,
    name: "Marvelous Balacs Lunchbox",
    iconAsset: 'assets/opportunities/items/9643.webp',
    marketable: true,
    vendorSellPrice: 100000,
  ),
  9768: ExchangeItem(
    id: 9768,
    name: "Garmoth's Scale",
    iconAsset: 'assets/opportunities/items/9768.webp',
    marketable: true,
    vendorSellPrice: 100000,
  ),
  11653: ExchangeItem(
    id: 11653,
    name: "Deboreka Necklace",
    iconAsset: 'assets/opportunities/items/11653.webp',
    marketable: true,
    vendorSellPrice: 500000,
  ),
  11882: ExchangeItem(
    id: 11882,
    name: "Deboreka Earring",
    iconAsset: 'assets/opportunities/items/11882.webp',
    marketable: true,
    vendorSellPrice: 900000,
  ),
  12094: ExchangeItem(
    id: 12094,
    name: "Deboreka Ring",
    iconAsset: 'assets/opportunities/items/12094.webp',
    marketable: true,
    vendorSellPrice: 900000,
  ),
  12276: ExchangeItem(
    id: 12276,
    name: "Deboreka Belt",
    iconAsset: 'assets/opportunities/items/12276.webp',
    marketable: true,
    vendorSellPrice: 900000,
  ),
  15265: ExchangeItem(
    id: 15265,
    name: "BON Dawn Crystal - Black Spirit's Rage",
    iconAsset: 'assets/opportunities/items/15265.webp',
    marketable: true,
  ),
  15268: ExchangeItem(
    id: 15268,
    name: "BON Dawn Crystal - Accuracy",
    iconAsset: 'assets/opportunities/items/15268.webp',
    marketable: true,
  ),
  15271: ExchangeItem(
    id: 15271,
    name: "BON Dawn Crystal - Damage Reduction",
    iconAsset: 'assets/opportunities/items/15271.webp',
    marketable: true,
  ),
  15274: ExchangeItem(
    id: 15274,
    name: "BON Dawn Crystal - Evasion",
    iconAsset: 'assets/opportunities/items/15274.webp',
    marketable: true,
  ),
  15628: ExchangeItem(
    id: 15628,
    name: "Black Magic Crystal - Harphia",
    iconAsset: 'assets/opportunities/items/15628.webp',
    marketable: true,
    vendorSellPrice: 358000,
  ),
  15629: ExchangeItem(
    id: 15629,
    name: "Black Magic Crystal - Cobelinus",
    iconAsset: 'assets/opportunities/items/15629.webp',
    marketable: true,
    vendorSellPrice: 358000,
  ),
  15630: ExchangeItem(
    id: 15630,
    name: "Black Magic Crystal - Viper",
    iconAsset: 'assets/opportunities/items/15630.webp',
    marketable: true,
    vendorSellPrice: 358000,
  ),
  15631: ExchangeItem(
    id: 15631,
    name: "Black Magic Crystal - Hystria",
    iconAsset: 'assets/opportunities/items/15631.webp',
    marketable: true,
    vendorSellPrice: 358000,
  ),
  15632: ExchangeItem(
    id: 15632,
    name: "Black Magic Crystal - Carmae",
    iconAsset: 'assets/opportunities/items/15632.webp',
    marketable: true,
    vendorSellPrice: 358000,
  ),
  15650: ExchangeItem(
    id: 15650,
    name: "Black Magic Crystal - Addis",
    iconAsset: 'assets/opportunities/items/15650.webp',
    marketable: true,
    vendorSellPrice: 358000,
  ),
  15677: ExchangeItem(
    id: 15677,
    name: "Rebellious Spirit Crystal",
    iconAsset: 'assets/opportunities/items/15677.webp',
    marketable: true,
    vendorSellPrice: 358000,
  ),
  16259: ExchangeItem(
    id: 16259,
    name: "[Event] Enhancement Help Kit I",
    iconAsset: 'assets/opportunities/items/16259.webp',
  ),
  16262: ExchangeItem(
    id: 16262,
    name: "Fine Accessory Box II",
    iconAsset: 'assets/opportunities/items/16262.webp',
  ),
  16653: ExchangeItem(
    id: 16653,
    name: "[Event] Perfume of Courage",
    iconAsset: 'assets/opportunities/items/16653.webp',
    marketable: true,
    vendorSellPrice: 156540,
  ),
  16709: ExchangeItem(
    id: 16709,
    name: "Choose Your Krogdalo's Horse Gear Box - Earth",
    iconAsset: 'assets/opportunities/items/16709.webp',
  ),
  16710: ExchangeItem(
    id: 16710,
    name: "Choose Your Krogdalo's Horse Gear Box - Sea",
    iconAsset: 'assets/opportunities/items/16710.webp',
  ),
  16711: ExchangeItem(
    id: 16711,
    name: "Choose Your Krogdalo's Horse Gear Box - Wind",
    iconAsset: 'assets/opportunities/items/16711.webp',
  ),
  16997: ExchangeItem(
    id: 16997,
    name: "[Event] Perfume of Khalk",
    iconAsset: 'assets/opportunities/items/16997.webp',
    marketable: true,
    vendorSellPrice: 156540,
  ),
  17413: ExchangeItem(
    id: 17413,
    name: "Inventory +16 Expansion Coupon",
    iconAsset: 'assets/opportunities/items/17413.webp',
  ),
  17567: ExchangeItem(
    id: 17567,
    name: "Elion's Blessing",
    iconAsset: 'assets/opportunities/items/17567.webp',
  ),
  17584: ExchangeItem(
    id: 17584,
    name: "Tears of the Wind",
    iconAsset: 'assets/opportunities/items/17584.webp',
  ),
  17598: ExchangeItem(
    id: 17598,
    name: "Artisan's Memory",
    iconAsset: 'assets/opportunities/items/17598.webp',
  ),
  17643: ExchangeItem(
    id: 17643,
    name: "Valks' Cry",
    iconAsset: 'assets/opportunities/items/17643.webp',
  ),
  17839: ExchangeItem(
    id: 17839,
    name: "Advice of Valks (+40)",
    iconAsset: 'assets/opportunities/items/17839.webp',
    marketable: true,
  ),
  17859: ExchangeItem(
    id: 17859,
    name: "Advice of Valks (+60)",
    iconAsset: 'assets/opportunities/items/17859.webp',
    marketable: true,
  ),
  17879: ExchangeItem(
    id: 17879,
    name: "Advice of Valks (+80)",
    iconAsset: 'assets/opportunities/items/17879.webp',
    marketable: true,
  ),
  17900: ExchangeItem(
    id: 17900,
    name: "Valks' Cry",
    iconAsset: 'assets/opportunities/items/17900.webp',
  ),
  18423: ExchangeItem(
    id: 18423,
    name: "[Pet] Wizard Gosphy",
    iconAsset: 'assets/opportunities/items/18423.webp',
  ),
  24213: ExchangeItem(
    id: 24213,
    name: "Ancient Artifact China",
    iconAsset: 'assets/opportunities/items/24213.webp',
    marketable: true,
  ),
  24214: ExchangeItem(
    id: 24214,
    name: "Ancient Artifact Pot",
    iconAsset: 'assets/opportunities/items/24214.webp',
    marketable: true,
  ),
  24634: ExchangeItem(
    id: 24634,
    name: "Ancient Slate Ornament",
    iconAsset: 'assets/opportunities/items/24634.webp',
    marketable: true,
  ),
  24841: ExchangeItem(
    id: 24841,
    name: "Ancient Kamel Statue",
    iconAsset: 'assets/opportunities/items/24841.webp',
    marketable: true,
  ),
  31535: ExchangeItem(
    id: 31535,
    name: "Pink Dolphin Sculpture",
    iconAsset: 'assets/opportunities/items/31535.webp',
    vendorSellPrice: 2000000,
  ),
  31536: ExchangeItem(
    id: 31536,
    name: "Migaloo Sculpture",
    iconAsset: 'assets/opportunities/items/31536.webp',
    vendorSellPrice: 2000000,
  ),
  31640: ExchangeItem(
    id: 31640,
    name: "[Event] Agent's Thunderous Rhythm",
    iconAsset: 'assets/opportunities/items/31640.webp',
  ),
  31643: ExchangeItem(
    id: 31643,
    name: "[Event] Brave Pumpkin Spirit",
    iconAsset: 'assets/opportunities/items/31643.webp',
  ),
  31644: ExchangeItem(
    id: 31644,
    name: "[Event] Thrifty Pumpkin Spirit",
    iconAsset: 'assets/opportunities/items/31644.webp',
  ),
  44350: ExchangeItem(
    id: 44350,
    name: "Yona's Fragment",
    iconAsset: 'assets/opportunities/items/44350.webp',
    marketable: true,
    vendorSellPrice: 50000,
  ),
  44367: ExchangeItem(
    id: 44367,
    name: "Garmoth's Horn",
    iconAsset: 'assets/opportunities/items/44367.webp',
  ),
  44475: ExchangeItem(
    id: 44475,
    name: "Embers of Despair",
    iconAsset: 'assets/opportunities/items/44475.webp',
    marketable: true,
    vendorSellPrice: 5000000,
  ),
  44498: ExchangeItem(
    id: 44498,
    name: "Embers of Frost",
    iconAsset: 'assets/opportunities/items/44498.webp',
    marketable: true,
    vendorSellPrice: 5000000,
  ),
  44928: ExchangeItem(
    id: 44928,
    name: "Bares Weapon Box",
    iconAsset: 'assets/opportunities/items/44928.webp',
  ),
  44929: ExchangeItem(
    id: 44929,
    name: "Kalis Weapon Box",
    iconAsset: 'assets/opportunities/items/44929.webp',
  ),
  44930: ExchangeItem(
    id: 44930,
    name: "Yuria Weapon Box",
    iconAsset: 'assets/opportunities/items/44930.webp',
  ),
  44931: ExchangeItem(
    id: 44931,
    name: "Offensive Sub-weapon Box",
    iconAsset: 'assets/opportunities/items/44931.webp',
  ),
  44932: ExchangeItem(
    id: 44932,
    name: "Accuracy Sub-weapon Box",
    iconAsset: 'assets/opportunities/items/44932.webp',
  ),
  44933: ExchangeItem(
    id: 44933,
    name: "Defensive Sub-weapon Box",
    iconAsset: 'assets/opportunities/items/44933.webp',
  ),
  45183: ExchangeItem(
    id: 45183,
    name: "[Event] Treasurable Memories Classic Box",
    iconAsset: 'assets/opportunities/items/45183.webp',
  ),
  46000: ExchangeItem(
    id: 46000,
    name: "MOD Oog Mk III Transformation Scroll",
    iconAsset: 'assets/opportunities/items/46000.webp',
  ),
  46895: ExchangeItem(
    id: 46895,
    name: "Blessing of Old Moon Pack (15 Days)",
    iconAsset: 'assets/opportunities/items/46895.webp',
  ),
  46935: ExchangeItem(
    id: 46935,
    name: "Choose Your Halloween Outfit Box",
    iconAsset: 'assets/opportunities/items/46935.webp',
  ),
  47695: ExchangeItem(
    id: 47695,
    name: "[Event] Value Pack (15 Days)",
    iconAsset: 'assets/opportunities/items/47695.webp',
  ),
  48213: ExchangeItem(
    id: 48213,
    name: "[Event] Maid for Hire Box",
    iconAsset: 'assets/opportunities/items/48213.webp',
  ),
  48224: ExchangeItem(
    id: 48224,
    name: "Choose Your Pet Box",
    iconAsset: 'assets/opportunities/items/48224.webp',
  ),
  48238: ExchangeItem(
    id: 48238,
    name: "Halloween Cosplay Box",
    iconAsset: 'assets/opportunities/items/48238.webp',
  ),
  48252: ExchangeItem(
    id: 48252,
    name: "Krogdalo Horse Gear Crafting Box",
    iconAsset: 'assets/opportunities/items/48252.webp',
  ),
  48972: ExchangeItem(
    id: 48972,
    name: "Mount Skill Selection Coupon",
    iconAsset: 'assets/opportunities/items/48972.webp',
  ),
  49009: ExchangeItem(
    id: 49009,
    name: "Ship License: Epheria Frigate",
    iconAsset: 'assets/opportunities/items/49009.webp',
    marketable: true,
    vendorSellPrice: 50000000,
  ),
  49011: ExchangeItem(
    id: 49011,
    name: "Ship License: Epheria Sailboat",
    iconAsset: 'assets/opportunities/items/49011.webp',
    marketable: true,
    vendorSellPrice: 10000000,
  ),
  49742: ExchangeItem(
    id: 49742,
    name: "Epheria Carrack: Toro Cannon",
    iconAsset: 'assets/opportunities/items/49742.webp',
    vendorSellPrice: 100,
  ),
  49743: ExchangeItem(
    id: 49743,
    name: "Epheria Carrack: Toro Sail",
    iconAsset: 'assets/opportunities/items/49743.webp',
    vendorSellPrice: 100,
  ),
  49744: ExchangeItem(
    id: 49744,
    name: "Epheria Carrack: Toro Figurehead",
    iconAsset: 'assets/opportunities/items/49744.webp',
    vendorSellPrice: 100,
  ),
  49745: ExchangeItem(
    id: 49745,
    name: "Epheria Carrack: Toro Plating",
    iconAsset: 'assets/opportunities/items/49745.webp',
    vendorSellPrice: 100,
  ),
  50152: ExchangeItem(
    id: 50152,
    name: "Horse Emblem: Tier 8 Golden Horse",
    iconAsset: 'assets/opportunities/items/50152.webp',
  ),
  50195: ExchangeItem(
    id: 50195,
    name: "Horse Emblem: Imperial Steed",
    iconAsset: 'assets/opportunities/items/50195.webp',
  ),
  51013: ExchangeItem(
    id: 51013,
    name: "Wagon Registration: Forest Path Wagon",
    iconAsset: 'assets/opportunities/items/51013.webp',
    marketable: true,
    vendorSellPrice: 20000000,
  ),
  56226: ExchangeItem(
    id: 56226,
    name: "Mischievous Jack Transformation Scroll",
    iconAsset: 'assets/opportunities/items/56226.webp',
  ),
  56229: ExchangeItem(
    id: 56229,
    name: "Cute Snowman Transformation Scroll",
    iconAsset: 'assets/opportunities/items/56229.webp',
  ),
  56281: ExchangeItem(
    id: 56281,
    name: "Choose Your Floramos Accessory Box",
    iconAsset: 'assets/opportunities/items/56281.webp',
  ),
  56335: ExchangeItem(
    id: 56335,
    name: "Golden Pigs Subjugation Token",
    iconAsset: 'assets/opportunities/items/56335.webp',
  ),
  59329: ExchangeItem(
    id: 59329,
    name: "Ravinia's Moss Remover",
    iconAsset: 'assets/opportunities/items/59329.webp',
    marketable: true,
    vendorSellPrice: 1,
  ),
  59882: ExchangeItem(
    id: 59882,
    name: "Ain Weapon Box",
    iconAsset: 'assets/opportunities/items/59882.webp',
  ),
  59883: ExchangeItem(
    id: 59883,
    name: "Seleth Weapon Box",
    iconAsset: 'assets/opportunities/items/59883.webp',
  ),
  59884: ExchangeItem(
    id: 59884,
    name: "Krea Weapon Box",
    iconAsset: 'assets/opportunities/items/59884.webp',
  ),
  59885: ExchangeItem(
    id: 59885,
    name: "Rosar Weapon Box",
    iconAsset: 'assets/opportunities/items/59885.webp',
  ),
  59886: ExchangeItem(
    id: 59886,
    name: "Krea Sub-weapon Box",
    iconAsset: 'assets/opportunities/items/59886.webp',
  ),
  59887: ExchangeItem(
    id: 59887,
    name: "Rosar Sub-weapon Box",
    iconAsset: 'assets/opportunities/items/59887.webp',
  ),
  65286: ExchangeItem(
    id: 65286,
    name: "Torn Treasure Map Piece Box",
    iconAsset: 'assets/opportunities/items/65286.webp',
  ),
  65293: ExchangeItem(
    id: 65293,
    name: "Crow Box of Relics",
    iconAsset: 'assets/opportunities/items/65293.webp',
  ),
  65294: ExchangeItem(
    id: 65294,
    name: "[Event] Gula's Courser Training Selection Box",
    iconAsset: 'assets/opportunities/items/65294.webp',
  ),
  65318: ExchangeItem(
    id: 65318,
    name: "Embers of Resonance",
    iconAsset: 'assets/opportunities/items/65318.webp',
    marketable: true,
    vendorSellPrice: 10000000,
  ),
  65619: ExchangeItem(
    id: 65619,
    name: "Seal of the Undying",
    iconAsset: 'assets/opportunities/items/65619.webp',
  ),
  289020: ExchangeItem(
    id: 289020,
    name: "Advice of Valks (+120)",
    iconAsset: 'assets/opportunities/items/289020.webp',
    marketable: true,
  ),
  289030: ExchangeItem(
    id: 289030,
    name: "Advice of Valks (+130)",
    iconAsset: 'assets/opportunities/items/289030.webp',
    marketable: true,
  ),
  289050: ExchangeItem(
    id: 289050,
    name: "Advice of Valks (+150)",
    iconAsset: 'assets/opportunities/items/289050.webp',
    marketable: true,
  ),
  289080: ExchangeItem(
    id: 289080,
    name: "Advice of Valks (+180)",
    iconAsset: 'assets/opportunities/items/289080.webp',
    marketable: true,
  ),
  320107: ExchangeItem(
    id: 320107,
    name: "Theiah's Orb",
    iconAsset: 'assets/opportunities/items/320107.webp',
  ),
  320190: ExchangeItem(
    id: 320190,
    name: "Courser's Aura",
    iconAsset: 'assets/opportunities/items/320190.webp',
  ),
  610203: ExchangeItem(
    id: 610203,
    name: "Choose Your 15-Day Box",
    iconAsset: 'assets/opportunities/items/610203.webp',
  ),
  611078: ExchangeItem(
    id: 611078,
    name: "[Event] Choose Your Premium Outfit Box",
    iconAsset: 'assets/opportunities/items/611078.webp',
  ),
  612785: ExchangeItem(
    id: 612785,
    name: "Crystal Restore Count Coupon (1 Time)",
    iconAsset: 'assets/opportunities/items/612785.webp',
  ),
  615889: ExchangeItem(
    id: 615889,
    name: "Ultimate Premium Enhancement Box",
    iconAsset: 'assets/opportunities/items/615889.webp',
  ),
  616410: ExchangeItem(
    id: 616410,
    name: "Choose Your Resplendent Storage Box",
    iconAsset: 'assets/opportunities/items/616410.webp',
  ),
  616920: ExchangeItem(
    id: 616920,
    name: "Sweet Premium Enhancement Box",
    iconAsset: 'assets/opportunities/items/616920.webp',
  ),
  622658: ExchangeItem(
    id: 622658,
    name: "Aureon Outfit Box",
    iconAsset: 'assets/opportunities/items/622658.webp',
  ),
  705533: ExchangeItem(
    id: 705533,
    name: "Preonne Necklace",
    iconAsset: 'assets/opportunities/items/705533.webp',
    marketable: true,
  ),
  705534: ExchangeItem(
    id: 705534,
    name: "Preonne Earring",
    iconAsset: 'assets/opportunities/items/705534.webp',
    marketable: true,
  ),
  705535: ExchangeItem(
    id: 705535,
    name: "Preonne Ring",
    iconAsset: 'assets/opportunities/items/705535.webp',
    marketable: true,
  ),
  705536: ExchangeItem(
    id: 705536,
    name: "Preonne Belt",
    iconAsset: 'assets/opportunities/items/705536.webp',
    marketable: true,
  ),
  721002: ExchangeItem(
    id: 721002,
    name: "Ancient Spirit Dust",
    iconAsset: 'assets/opportunities/items/721002.webp',
    marketable: true,
    vendorSellPrice: 3000,
  ),
  721018: ExchangeItem(
    id: 721018,
    name: "Belongings of an Adventurer",
    iconAsset: 'assets/opportunities/items/721018.webp',
  ),
  721096: ExchangeItem(
    id: 721096,
    name: "Dreamy Crystal of Balance",
    iconAsset: 'assets/opportunities/items/721096.webp',
  ),
  750107: ExchangeItem(
    id: 750107,
    name: "Caphras Stone Bundle",
    iconAsset: 'assets/opportunities/items/750107.webp',
  ),
  750282: ExchangeItem(
    id: 750282,
    name: "[Event] Tier 8 Horse Emblem Box",
    iconAsset: 'assets/opportunities/items/750282.webp',
  ),
  750331: ExchangeItem(
    id: 750331,
    name: "[Event] Remnants of Destiny",
    iconAsset: 'assets/opportunities/items/750331.webp',
  ),
  750367: ExchangeItem(
    id: 750367,
    name: "[Event] Extra Mount EXP Scroll (10 Hours)",
    iconAsset: 'assets/opportunities/items/750367.webp',
  ),
  750503: ExchangeItem(
    id: 750503,
    name: "[Event] Shakatu's Shiny Box (Combat)",
    iconAsset: 'assets/opportunities/items/750503.webp',
  ),
  750504: ExchangeItem(
    id: 750504,
    name: "[Event] Shakatu's Shiny Box (Life)",
    iconAsset: 'assets/opportunities/items/750504.webp',
  ),
  750549: ExchangeItem(
    id: 750549,
    name: "[Event] Horse Emblem Box",
    iconAsset: 'assets/opportunities/items/750549.webp',
  ),
  750589: ExchangeItem(
    id: 750589,
    name: "[Event] Giovan Grolin's Support Scroll",
    iconAsset: 'assets/opportunities/items/750589.webp',
  ),
  750704: ExchangeItem(
    id: 750704,
    name: "[Event] Rare Courser Training Box",
    iconAsset: 'assets/opportunities/items/750704.webp',
  ),
  750708: ExchangeItem(
    id: 750708,
    name: "Combat & Skill EXP 300% Scroll (60 min)",
    iconAsset: 'assets/opportunities/items/750708.webp',
  ),
  752150: ExchangeItem(
    id: 752150,
    name: "[Event] Halloween Gosphy Cookie",
    iconAsset: 'assets/opportunities/items/752150.webp',
  ),
  752189: ExchangeItem(
    id: 752189,
    name: "[Event] Courser Training Box",
    iconAsset: 'assets/opportunities/items/752189.webp',
  ),
  752220: ExchangeItem(
    id: 752220,
    name: "Weapon Exchange Coupon Box",
    iconAsset: 'assets/opportunities/items/752220.webp',
  ),
  752225: ExchangeItem(
    id: 752225,
    name: "[Event] Jetina's Golden Seal",
    iconAsset: 'assets/opportunities/items/752225.webp',
  ),
  752364: ExchangeItem(
    id: 752364,
    name: "[Crasher] Fierce Pine Blader Transformation Scroll",
    iconAsset: 'assets/opportunities/items/752364.webp',
  ),
  752365: ExchangeItem(
    id: 752365,
    name: "[Crasher] Noble Sea Urchin Shaman Transformation Scroll",
    iconAsset: 'assets/opportunities/items/752365.webp',
  ),
  752366: ExchangeItem(
    id: 752366,
    name: "[Crasher] Holy Date Priest Transformation Scroll",
    iconAsset: 'assets/opportunities/items/752366.webp',
  ),
  752367: ExchangeItem(
    id: 752367,
    name: "[Crasher] Solitary Conch Blader Transformation Scroll",
    iconAsset: 'assets/opportunities/items/752367.webp',
  ),
  752368: ExchangeItem(
    id: 752368,
    name: "[Crasher] Dreaded Scales Shaman Transformation Scroll",
    iconAsset: 'assets/opportunities/items/752368.webp',
  ),
  752369: ExchangeItem(
    id: 752369,
    name: "[Crasher] Aloof Sea Cucumber Priest Transformation Scroll",
    iconAsset: 'assets/opportunities/items/752369.webp',
  ),
  752459: ExchangeItem(
    id: 752459,
    name: "[Event] Energy Gourd Bottle",
    iconAsset: 'assets/opportunities/items/752459.webp',
  ),
  752579: ExchangeItem(
    id: 752579,
    name: "MOD Mago Mk V Transformation Scroll",
    iconAsset: 'assets/opportunities/items/752579.webp',
  ),
  752643: ExchangeItem(
    id: 752643,
    name: "[Event] Jewel of Imperfect Power",
    iconAsset: 'assets/opportunities/items/752643.webp',
  ),
  752682: ExchangeItem(
    id: 752682,
    name: "[Event] Reward Seal",
    iconAsset: 'assets/opportunities/items/752682.webp',
  ),
  752685: ExchangeItem(
    id: 752685,
    name: "[Event] Transform Crystal",
    iconAsset: 'assets/opportunities/items/752685.webp',
  ),
  757008: ExchangeItem(
    id: 757008,
    name: "Mythical Censer",
    iconAsset: 'assets/opportunities/items/757008.webp',
    vendorSellPrice: 1000000,
  ),
  757031: ExchangeItem(
    id: 757031,
    name: "Fiery Celerity Draught",
    iconAsset: 'assets/opportunities/items/757031.webp',
    marketable: true,
    vendorSellPrice: 500000,
  ),
  757183: ExchangeItem(
    id: 757183,
    name: "Dehkima: Token of the Oath",
    iconAsset: 'assets/opportunities/items/757183.webp',
  ),
  757407: ExchangeItem(
    id: 757407,
    name: "Baermalo Hona's Supreme Cooking Repair Tool",
    iconAsset: 'assets/opportunities/items/757407.webp',
    vendorSellPrice: 84000,
  ),
  757409: ExchangeItem(
    id: 757409,
    name: "Lomerun's Supreme Alchemy Repair Tool",
    iconAsset: 'assets/opportunities/items/757409.webp',
    vendorSellPrice: 84000,
  ),
  757434: ExchangeItem(
    id: 757434,
    name: "Supreme Old Moon Box",
    iconAsset: 'assets/opportunities/items/757434.webp',
  ),
  757553: ExchangeItem(
    id: 757553,
    name: "[Event] Old Moon Boss Seal",
    iconAsset: 'assets/opportunities/items/757553.webp',
  ),
  760716: ExchangeItem(
    id: 760716,
    name: "[Season] Seal of Journey",
    iconAsset: 'assets/opportunities/items/760716.webp',
  ),
  760738: ExchangeItem(
    id: 760738,
    name: "[Event] Dim Origin of Dark Hunger",
    iconAsset: 'assets/opportunities/items/760738.webp',
  ),
  760981: ExchangeItem(
    id: 760981,
    name: "Krogdalo Horse Gear Crafting Box II",
    iconAsset: 'assets/opportunities/items/760981.webp',
  ),
  760986: ExchangeItem(
    id: 760986,
    name: "[Event] Life Enhancement Help Kit III",
    iconAsset: 'assets/opportunities/items/760986.webp',
  ),
  760990: ExchangeItem(
    id: 760990,
    name: "Tuvala Weapon Exchange Coupon Box",
    iconAsset: 'assets/opportunities/items/760990.webp',
  ),
  760991: ExchangeItem(
    id: 760991,
    name: "Breath, Strength, Health Coupon Box",
    iconAsset: 'assets/opportunities/items/760991.webp',
  ),
  761014: ExchangeItem(
    id: 761014,
    name: "Blazing Loot Box",
    iconAsset: 'assets/opportunities/items/761014.webp',
  ),
  761066: ExchangeItem(
    id: 761066,
    name: "Medal of Sylvia",
    iconAsset: 'assets/opportunities/items/761066.webp',
  ),
  761073: ExchangeItem(
    id: 761073,
    name: "Ellie's Magical Elixir",
    iconAsset: 'assets/opportunities/items/761073.webp',
  ),
  761074: ExchangeItem(
    id: 761074,
    name: "Fughar's Magical Elixir",
    iconAsset: 'assets/opportunities/items/761074.webp',
  ),
  761098: ExchangeItem(
    id: 761098,
    name: "Boss Blitz Token - Bulgasal",
    iconAsset: 'assets/opportunities/items/761098.webp',
  ),
  761099: ExchangeItem(
    id: 761099,
    name: "Boss Blitz Token - Dark Bonghwang",
    iconAsset: 'assets/opportunities/items/761099.webp',
  ),
  761100: ExchangeItem(
    id: 761100,
    name: "Boss Blitz Token - Jigwi",
    iconAsset: 'assets/opportunities/items/761100.webp',
  ),
  761102: ExchangeItem(
    id: 761102,
    name: "Boss Blitz Token - Deposed Crown Prince",
    iconAsset: 'assets/opportunities/items/761102.webp',
  ),
  761103: ExchangeItem(
    id: 761103,
    name: "Boss Blitz Token - Blue-clad Youth",
    iconAsset: 'assets/opportunities/items/761103.webp',
  ),
  761104: ExchangeItem(
    id: 761104,
    name: "Boss Blitz Token - Uturi",
    iconAsset: 'assets/opportunities/items/761104.webp',
  ),
  761105: ExchangeItem(
    id: 761105,
    name: "Boss Blitz Token - Bihyung",
    iconAsset: 'assets/opportunities/items/761105.webp',
  ),
  761115: ExchangeItem(
    id: 761115,
    name: "[Title] Fe-nominal",
    iconAsset: 'assets/opportunities/items/761115.webp',
  ),
  761116: ExchangeItem(
    id: 761116,
    name: "[Title] Pumpin' Iron",
    iconAsset: 'assets/opportunities/items/761116.webp',
  ),
  761117: ExchangeItem(
    id: 761117,
    name: "[Title] Iron Deficient",
    iconAsset: 'assets/opportunities/items/761117.webp',
  ),
  761118: ExchangeItem(
    id: 761118,
    name: "[Title] Gettin' Jigwi Wit It",
    iconAsset: 'assets/opportunities/items/761118.webp',
  ),
  761119: ExchangeItem(
    id: 761119,
    name: "[Title] The Jigwi's Up!",
    iconAsset: 'assets/opportunities/items/761119.webp',
  ),
  761120: ExchangeItem(
    id: 761120,
    name: "[Title] Played with Fire",
    iconAsset: 'assets/opportunities/items/761120.webp',
  ),
  761121: ExchangeItem(
    id: 761121,
    name: "[Title] That's Not How It's Done",
    iconAsset: 'assets/opportunities/items/761121.webp',
  ),
  761122: ExchangeItem(
    id: 761122,
    name: "[Title] 10 Outta 10",
    iconAsset: 'assets/opportunities/items/761122.webp',
  ),
  761123: ExchangeItem(
    id: 761123,
    name: "[Title] Sorry, My Friends",
    iconAsset: 'assets/opportunities/items/761123.webp',
  ),
  761124: ExchangeItem(
    id: 761124,
    name: "[Title] Un-bean-ievable Weapon",
    iconAsset: 'assets/opportunities/items/761124.webp',
  ),
  761125: ExchangeItem(
    id: 761125,
    name: "[Title] Uturi-turi!",
    iconAsset: 'assets/opportunities/items/761125.webp',
  ),
  761126: ExchangeItem(
    id: 761126,
    name: "[Title] You Bean What You Soy",
    iconAsset: 'assets/opportunities/items/761126.webp',
  ),
  761127: ExchangeItem(
    id: 761127,
    name: "[Title] Bonghwang",
    iconAsset: 'assets/opportunities/items/761127.webp',
  ),
  761128: ExchangeItem(
    id: 761128,
    name: "[Title] Just Keep Flappin'",
    iconAsset: 'assets/opportunities/items/761128.webp',
  ),
  761129: ExchangeItem(
    id: 761129,
    name: "[Title] Up in the Sky, Look! It's a Bird?",
    iconAsset: 'assets/opportunities/items/761129.webp',
  ),
  761130: ExchangeItem(
    id: 761130,
    name: "[Title] Deposed Crown Prince",
    iconAsset: 'assets/opportunities/items/761130.webp',
  ),
  761131: ExchangeItem(
    id: 761131,
    name: "[Title] Full Moon",
    iconAsset: 'assets/opportunities/items/761131.webp',
  ),
  761132: ExchangeItem(
    id: 761132,
    name: "[Title] Lunar Eclipse",
    iconAsset: 'assets/opportunities/items/761132.webp',
  ),
  761133: ExchangeItem(
    id: 761133,
    name: "[Title] Can't Wane to Be King",
    iconAsset: 'assets/opportunities/items/761133.webp',
  ),
  761134: ExchangeItem(
    id: 761134,
    name: "[Title] Goodnight Moon",
    iconAsset: 'assets/opportunities/items/761134.webp',
  ),
  761135: ExchangeItem(
    id: 761135,
    name: "[Title] Bihyung-over",
    iconAsset: 'assets/opportunities/items/761135.webp',
  ),
  761136: ExchangeItem(
    id: 761136,
    name: "[Title] Bihyung, M.D.",
    iconAsset: 'assets/opportunities/items/761136.webp',
  ),
  761137: ExchangeItem(
    id: 761137,
    name: "[Title] Heal and Scab",
    iconAsset: 'assets/opportunities/items/761137.webp',
  ),
  761282: ExchangeItem(
    id: 761282,
    name: "[Event] Secret Book of Old Moon (15 Days)",
    iconAsset: 'assets/opportunities/items/761282.webp',
  ),
  761283: ExchangeItem(
    id: 761283,
    name: "[Event] Blessing of Kamasylve (15 Days)",
    iconAsset: 'assets/opportunities/items/761283.webp',
  ),
  761351: ExchangeItem(
    id: 761351,
    name: "Chiro's Epheria Carrack Ship Equipment Selection Box",
    iconAsset: 'assets/opportunities/items/761351.webp',
  ),
  761707: ExchangeItem(
    id: 761707,
    name: "Oquilla's Origin Stone",
    iconAsset: 'assets/opportunities/items/761707.webp',
  ),
  761708: ExchangeItem(
    id: 761708,
    name: "Deep Sea Crystal Box",
    iconAsset: 'assets/opportunities/items/761708.webp',
  ),
  761908: ExchangeItem(
    id: 761908,
    name: "Bundle of 500 Crow Coins",
    iconAsset: 'assets/opportunities/items/761908.webp',
  ),
  761976: ExchangeItem(
    id: 761976,
    name: "[Academy] Olvia Academy Coin",
    iconAsset: 'assets/opportunities/items/761976.webp',
  ),
  766107: ExchangeItem(
    id: 766107,
    name: "Imperfect Lightstone of Flora",
    iconAsset: 'assets/opportunities/items/766107.webp',
    marketable: true,
    vendorSellPrice: 50000,
  ),
  767024: ExchangeItem(
    id: 767024,
    name: "[Event] Thankful Premium Outfit Box",
    iconAsset: 'assets/opportunities/items/767024.webp',
  ),
  767116: ExchangeItem(
    id: 767116,
    name: "1 Jigwi Emoji (Permanent)",
    iconAsset: 'assets/opportunities/items/767116.webp',
  ),
  767117: ExchangeItem(
    id: 767117,
    name: "1 Blue-clad Youth Emoji (Permanent)",
    iconAsset: 'assets/opportunities/items/767117.webp',
  ),
  767118: ExchangeItem(
    id: 767118,
    name: "1 Uturi Emoji (Permanent)",
    iconAsset: 'assets/opportunities/items/767118.webp',
  ),
  767119: ExchangeItem(
    id: 767119,
    name: "1 Bulgasal Emoji (Permanent)",
    iconAsset: 'assets/opportunities/items/767119.webp',
  ),
  767120: ExchangeItem(
    id: 767120,
    name: "1 Bihyung Emoji (Permanent)",
    iconAsset: 'assets/opportunities/items/767120.webp',
  ),
  767122: ExchangeItem(
    id: 767122,
    name: "1 Deposed Crown Prince Emoji (Permanent)",
    iconAsset: 'assets/opportunities/items/767122.webp',
  ),
  767123: ExchangeItem(
    id: 767123,
    name: "1 Dark Bonghwang Emoji (Permanent)",
    iconAsset: 'assets/opportunities/items/767123.webp',
  ),
  767172: ExchangeItem(
    id: 767172,
    name: "Memory Fragment Bundle",
    iconAsset: 'assets/opportunities/items/767172.webp',
  ),
  767243: ExchangeItem(
    id: 767243,
    name: "Choose Your Rare Hammer Box",
    iconAsset: 'assets/opportunities/items/767243.webp',
  ),
  767291: ExchangeItem(
    id: 767291,
    name: "Obsidian Hammer",
    iconAsset: 'assets/opportunities/items/767291.webp',
  ),
  767703: ExchangeItem(
    id: 767703,
    name: "Tidal Token",
    iconAsset: 'assets/opportunities/items/767703.webp',
  ),
  767899: ExchangeItem(
    id: 767899,
    name: "[Title] Fisher",
    iconAsset: 'assets/opportunities/items/767899.webp',
  ),
  767969: ExchangeItem(
    id: 767969,
    name: "Blessing of Mystic Beasts - All AP",
    iconAsset: 'assets/opportunities/items/767969.webp',
    marketable: true,
  ),
  767971: ExchangeItem(
    id: 767971,
    name: "Blessing of Mystic Beasts - Damage Reduction",
    iconAsset: 'assets/opportunities/items/767971.webp',
    marketable: true,
  ),
  768064: ExchangeItem(
    id: 768064,
    name: "Secret Book of Florin",
    iconAsset: 'assets/opportunities/items/768064.webp',
    marketable: true,
  ),
  768520: ExchangeItem(
    id: 768520,
    name: "Golden Blessing of Agris Box",
    iconAsset: 'assets/opportunities/items/768520.webp',
  ),
  768897: ExchangeItem(
    id: 768897,
    name: "[Event] Imperial Training Delivery Invoice",
    iconAsset: 'assets/opportunities/items/768897.webp',
  ),
  768923: ExchangeItem(
    id: 768923,
    name: "Plump Coelacanth",
    iconAsset: 'assets/opportunities/items/768923.webp',
  ),
  790596: ExchangeItem(
    id: 790596,
    name: "[Event] Myop Transformation Scroll",
    iconAsset: 'assets/opportunities/items/790596.webp',
  ),
  790597: ExchangeItem(
    id: 790597,
    name: "[Event] Turt Transformation Scroll",
    iconAsset: 'assets/opportunities/items/790597.webp',
  ),
  790694: ExchangeItem(
    id: 790694,
    name: "Void Tainted Whispers",
    iconAsset: 'assets/opportunities/items/790694.webp',
  ),
  790695: ExchangeItem(
    id: 790695,
    name: "[Academy] Choose Your Adventurer's Life Starter Box",
    iconAsset: 'assets/opportunities/items/790695.webp',
  ),
  790778: ExchangeItem(
    id: 790778,
    name: "Wavelit Crystal",
    iconAsset: 'assets/opportunities/items/790778.webp',
  ),
  790891: ExchangeItem(
    id: 790891,
    name: "[Event] Choose Your Artisan Worker Box III",
    iconAsset: 'assets/opportunities/items/790891.webp',
  ),
  820970: ExchangeItem(
    id: 820970,
    name: "Blood-red Fire Aura",
    iconAsset: 'assets/opportunities/items/820970.webp',
  ),
  820971: ExchangeItem(
    id: 820971,
    name: "Gentle Moon Aura",
    iconAsset: 'assets/opportunities/items/820971.webp',
  ),
  820979: ExchangeItem(
    id: 820979,
    name: "Essence of Dawn",
    iconAsset: 'assets/opportunities/items/820979.webp',
    marketable: true,
  ),
  820980: ExchangeItem(
    id: 820980,
    name: "Essence of Dawn - Black Spirit's Rage",
    iconAsset: 'assets/opportunities/items/820980.webp',
    marketable: true,
  ),
  820981: ExchangeItem(
    id: 820981,
    name: "Essence of Dawn - Accuracy",
    iconAsset: 'assets/opportunities/items/820981.webp',
    marketable: true,
  ),
  820982: ExchangeItem(
    id: 820982,
    name: "Essence of Dawn - Damage Reduction",
    iconAsset: 'assets/opportunities/items/820982.webp',
    marketable: true,
  ),
  820983: ExchangeItem(
    id: 820983,
    name: "Essence of Dawn - Evasion",
    iconAsset: 'assets/opportunities/items/820983.webp',
    marketable: true,
  ),
  821259: ExchangeItem(
    id: 821259,
    name: "Caphras Essence",
    iconAsset: 'assets/opportunities/items/821259.webp',
    marketable: true,
    vendorSellPrice: 2500,
  ),
  821422: ExchangeItem(
    id: 821422,
    name: "Twilight of the End - Earring",
    iconAsset: 'assets/opportunities/items/821422.webp',
    marketable: true,
  ),
  821423: ExchangeItem(
    id: 821423,
    name: "Twilight of the End - Ring",
    iconAsset: 'assets/opportunities/items/821423.webp',
    marketable: true,
  ),
  821460: ExchangeItem(
    id: 821460,
    name: "Nev's Fragment",
    iconAsset: 'assets/opportunities/items/821460.webp',
    marketable: true,
    vendorSellPrice: 5000000,
  ),
  821471: ExchangeItem(
    id: 821471,
    name: "Fusion Shard",
    iconAsset: 'assets/opportunities/items/821471.webp',
    marketable: true,
    vendorSellPrice: 250000,
  ),
  830050: ExchangeItem(
    id: 830050,
    name: "[Event] Choose Your Concentrated Boss Crystal Box",
    iconAsset: 'assets/opportunities/items/830050.webp',
  ),
  830126: ExchangeItem(
    id: 830126,
    name: "[Event] Choose Your Artisan Worker Box II",
    iconAsset: 'assets/opportunities/items/830126.webp',
  ),
  830127: ExchangeItem(
    id: 830127,
    name: "Combat/Skill EXP Exchange Coupon",
    iconAsset: 'assets/opportunities/items/830127.webp',
  ),
  830200: ExchangeItem(
    id: 830200,
    name: "[Event] Choose Your Skill Change Coupon Box",
    iconAsset: 'assets/opportunities/items/830200.webp',
  ),
  830301: ExchangeItem(
    id: 830301,
    name: "[Event] Enhancement Help Kit V",
    iconAsset: 'assets/opportunities/items/830301.webp',
  ),
  860035: ExchangeItem(
    id: 860035,
    name: "Box of 20 Cron Stones",
    iconAsset: 'assets/opportunities/items/860035.webp',
  ),
  860040: ExchangeItem(
    id: 860040,
    name: "Choose Your Resplendent Journey Box",
    iconAsset: 'assets/opportunities/items/860040.webp',
  ),
  860114: ExchangeItem(
    id: 860114,
    name: "Transcended Premium Enhancement Box",
    iconAsset: 'assets/opportunities/items/860114.webp',
  ),
  860139: ExchangeItem(
    id: 860139,
    name: "Advice of Valks (+300) Box",
    iconAsset: 'assets/opportunities/items/860139.webp',
  ),
  860144: ExchangeItem(
    id: 860144,
    name: "Advice of Valks (+250) Box",
    iconAsset: 'assets/opportunities/items/860144.webp',
  ),
  860149: ExchangeItem(
    id: 860149,
    name: "Advice of Valks (+200) Box",
    iconAsset: 'assets/opportunities/items/860149.webp',
  ),
  860178: ExchangeItem(
    id: 860178,
    name: "[Solare] Seal of the Sun",
    iconAsset: 'assets/opportunities/items/860178.webp',
  ),
  860182: ExchangeItem(
    id: 860182,
    name: "[Title] Rage Hungry",
    iconAsset: 'assets/opportunities/items/860182.webp',
  ),
  860183: ExchangeItem(
    id: 860183,
    name: "[Title] Just Do It!!",
    iconAsset: 'assets/opportunities/items/860183.webp',
  ),
  860184: ExchangeItem(
    id: 860184,
    name: "[Title] Hard Carry",
    iconAsset: 'assets/opportunities/items/860184.webp',
  ),
  860185: ExchangeItem(
    id: 860185,
    name: "[Title] THE SUN",
    iconAsset: 'assets/opportunities/items/860185.webp',
  ),
  860195: ExchangeItem(
    id: 860195,
    name: "Choose Your Solare Special Title Box",
    iconAsset: 'assets/opportunities/items/860195.webp',
  ),
  860207: ExchangeItem(
    id: 860207,
    name: "Forgotten Ancient Treasure Chest",
    iconAsset: 'assets/opportunities/items/860207.webp',
  ),
  860216: ExchangeItem(
    id: 860216,
    name: "Faded Golden Seal",
    iconAsset: 'assets/opportunities/items/860216.webp',
  ),
  860218: ExchangeItem(
    id: 860218,
    name: "Radiant Glyph Treasure Chest",
    iconAsset: 'assets/opportunities/items/860218.webp',
  ),
  860279: ExchangeItem(
    id: 860279,
    name: "Choose Your Warm Journey Box",
    iconAsset: 'assets/opportunities/items/860279.webp',
  ),
  860318: ExchangeItem(
    id: 860318,
    name: "Box of 100 Cron Stones",
    iconAsset: 'assets/opportunities/items/860318.webp',
  ),
  860329: ExchangeItem(
    id: 860329,
    name: "Dreamy Butterfly Box",
    iconAsset: 'assets/opportunities/items/860329.webp',
  ),
  860330: ExchangeItem(
    id: 860330,
    name: "Radiant Dream Box",
    iconAsset: 'assets/opportunities/items/860330.webp',
  ),
  860333: ExchangeItem(
    id: 860333,
    name: "Dreamer's Seal",
    iconAsset: 'assets/opportunities/items/860333.webp',
  ),
  860335: ExchangeItem(
    id: 860335,
    name: "Box of 30 Cron Stones",
    iconAsset: 'assets/opportunities/items/860335.webp',
  ),
  860339: ExchangeItem(
    id: 860339,
    name: "[Event] Choose Your Rainbow Outfit Box",
    iconAsset: 'assets/opportunities/items/860339.webp',
  ),
  860344: ExchangeItem(
    id: 860344,
    name: "Choose Your Ultimate Enhancement Box",
    iconAsset: 'assets/opportunities/items/860344.webp',
  ),
  860469: ExchangeItem(
    id: 860469,
    name: "Seal of the Noble Oath",
    iconAsset: 'assets/opportunities/items/860469.webp',
  ),
  860471: ExchangeItem(
    id: 860471,
    name: "[Title] Knight",
    iconAsset: 'assets/opportunities/items/860471.webp',
  ),
  890061: ExchangeItem(
    id: 890061,
    name: "Imperial Reward Seal - [Cooking]",
    iconAsset: 'assets/opportunities/items/890061.webp',
  ),
  890062: ExchangeItem(
    id: 890062,
    name: "Imperial Reward Seal - [Alchemy]",
    iconAsset: 'assets/opportunities/items/890062.webp',
  ),
  890063: ExchangeItem(
    id: 890063,
    name: "Imperial Reward Seal - [Fishing]",
    iconAsset: 'assets/opportunities/items/890063.webp',
  ),
  890064: ExchangeItem(
    id: 890064,
    name: "Imperial Reward Seal - [Training]",
    iconAsset: 'assets/opportunities/items/890064.webp',
  ),
  890065: ExchangeItem(
    id: 890065,
    name: "Imperial Reward Seal - [Work Supervisor]",
    iconAsset: 'assets/opportunities/items/890065.webp',
  ),
  890066: ExchangeItem(
    id: 890066,
    name: "Imperial Reward Seal - [Subjugation]",
    iconAsset: 'assets/opportunities/items/890066.webp',
  ),
  890076: ExchangeItem(
    id: 890076,
    name: "[Season] Adventure Token",
    iconAsset: 'assets/opportunities/items/890076.webp',
  ),
  890077: ExchangeItem(
    id: 890077,
    name: "Patrigio's Pocket Watch Support Box",
    iconAsset: 'assets/opportunities/items/890077.webp',
  ),
  890078: ExchangeItem(
    id: 890078,
    name: "[Season] Special Support Box",
    iconAsset: 'assets/opportunities/items/890078.webp',
  ),
  890085: ExchangeItem(
    id: 890085,
    name: "Agris Gold Coin",
    iconAsset: 'assets/opportunities/items/890085.webp',
  ),
  890524: ExchangeItem(
    id: 890524,
    name: "[Velia] Professional Worker Contract Box",
    iconAsset: 'assets/opportunities/items/890524.webp',
  ),
  890525: ExchangeItem(
    id: 890525,
    name: "[Heidel] Professional Worker Contract Box",
    iconAsset: 'assets/opportunities/items/890525.webp',
  ),
  890526: ExchangeItem(
    id: 890526,
    name: "[Calpheon] Professional Worker Contract Box",
    iconAsset: 'assets/opportunities/items/890526.webp',
  ),
  890527: ExchangeItem(
    id: 890527,
    name: "[Altinova] Professional Worker Contract Box",
    iconAsset: 'assets/opportunities/items/890527.webp',
  ),
  890528: ExchangeItem(
    id: 890528,
    name: "[Grána] Professional Worker Contract Box",
    iconAsset: 'assets/opportunities/items/890528.webp',
  ),
  890529: ExchangeItem(
    id: 890529,
    name: "[O'draxxia] Professional Worker Contract Box",
    iconAsset: 'assets/opportunities/items/890529.webp',
  ),
  890530: ExchangeItem(
    id: 890530,
    name: "[Duvencrune] Professional Worker Contract Box",
    iconAsset: 'assets/opportunities/items/890530.webp',
  ),
  890531: ExchangeItem(
    id: 890531,
    name: "[Eilton] Professional Worker Contract Box",
    iconAsset: 'assets/opportunities/items/890531.webp',
  ),
  890532: ExchangeItem(
    id: 890532,
    name: "[Valencia] Professional Worker Contract Box",
    iconAsset: 'assets/opportunities/items/890532.webp',
  ),
  890533: ExchangeItem(
    id: 890533,
    name: "[Yukjo Street] Professional Worker Contract Box",
    iconAsset: 'assets/opportunities/items/890533.webp',
  ),
  890534: ExchangeItem(
    id: 890534,
    name: "[Moodle Village] Professional Worker Contract Box",
    iconAsset: 'assets/opportunities/items/890534.webp',
  ),
  890535: ExchangeItem(
    id: 890535,
    name: "[Muzgar] Professional Worker Contract Box",
    iconAsset: 'assets/opportunities/items/890535.webp',
  ),
  890536: ExchangeItem(
    id: 890536,
    name: "[Hakinza Sanctuary] Professional Worker Contract Box",
    iconAsset: 'assets/opportunities/items/890536.webp',
  ),
  890537: ExchangeItem(
    id: 890537,
    name: "[Angavu Outpost] Professional Worker Contract Box",
    iconAsset: 'assets/opportunities/items/890537.webp',
  ),
  890538: ExchangeItem(
    id: 890538,
    name: "[Velia] Worker Contract Box",
    iconAsset: 'assets/opportunities/items/890538.webp',
  ),
  890539: ExchangeItem(
    id: 890539,
    name: "[Heidel] Worker Contract Box",
    iconAsset: 'assets/opportunities/items/890539.webp',
  ),
  890540: ExchangeItem(
    id: 890540,
    name: "[Calpheon] Worker Contract Box",
    iconAsset: 'assets/opportunities/items/890540.webp',
  ),
  890541: ExchangeItem(
    id: 890541,
    name: "[Altinova] Worker Contract Box",
    iconAsset: 'assets/opportunities/items/890541.webp',
  ),
  890542: ExchangeItem(
    id: 890542,
    name: "[Grána] Worker Contract Box",
    iconAsset: 'assets/opportunities/items/890542.webp',
  ),
  890543: ExchangeItem(
    id: 890543,
    name: "[O'draxxia] Worker Contract Box",
    iconAsset: 'assets/opportunities/items/890543.webp',
  ),
  890544: ExchangeItem(
    id: 890544,
    name: "[Duvencrune] Worker Contract Box",
    iconAsset: 'assets/opportunities/items/890544.webp',
  ),
  890545: ExchangeItem(
    id: 890545,
    name: "[Eilton] Worker Contract Box",
    iconAsset: 'assets/opportunities/items/890545.webp',
  ),
  890546: ExchangeItem(
    id: 890546,
    name: "[Valencia] Worker Contract Box",
    iconAsset: 'assets/opportunities/items/890546.webp',
  ),
  890547: ExchangeItem(
    id: 890547,
    name: "[Yukjo Street] Worker Contract Box",
    iconAsset: 'assets/opportunities/items/890547.webp',
  ),
  890548: ExchangeItem(
    id: 890548,
    name: "[Moodle Village] Worker Contract Box",
    iconAsset: 'assets/opportunities/items/890548.webp',
  ),
  890549: ExchangeItem(
    id: 890549,
    name: "[Muzgar] Worker Contract Box",
    iconAsset: 'assets/opportunities/items/890549.webp',
  ),
  890550: ExchangeItem(
    id: 890550,
    name: "[Hakinza Sanctuary] Worker Contract Box",
    iconAsset: 'assets/opportunities/items/890550.webp',
  ),
  890551: ExchangeItem(
    id: 890551,
    name: "[Angavu Outpost] Worker Contract Box",
    iconAsset: 'assets/opportunities/items/890551.webp',
  ),
  890552: ExchangeItem(
    id: 890552,
    name: "Rare Courser Training Reward Box",
    iconAsset: 'assets/opportunities/items/890552.webp',
  ),
  950101: ExchangeItem(
    id: 950101,
    name: "Hardcore Honor",
    iconAsset: 'assets/opportunities/items/950101.webp',
  ),
  965001: ExchangeItem(
    id: 965001,
    name: "Hardcore Gold Bar Box",
    iconAsset: 'assets/opportunities/items/965001.webp',
  ),
  1000138: ExchangeItem(
    id: 1000138,
    name: "Choose Your Pet Title Box",
    iconAsset: 'assets/opportunities/items/1000138.webp',
  ),
  1000243: ExchangeItem(
    id: 1000243,
    name: "[Event] Resplendent Shakatu's Seal",
    iconAsset: 'assets/opportunities/items/1000243.webp',
  ),
  1000245: ExchangeItem(
    id: 1000245,
    name: "[Event] Shiny Gold Bar Box",
    iconAsset: 'assets/opportunities/items/1000245.webp',
  ),
  1000246: ExchangeItem(
    id: 1000246,
    name: "[Title] Desert Night",
    iconAsset: 'assets/opportunities/items/1000246.webp',
  ),
  1000249: ExchangeItem(
    id: 1000249,
    name: "Cup Crafting Box",
    iconAsset: 'assets/opportunities/items/1000249.webp',
  ),
  1000339: ExchangeItem(
    id: 1000339,
    name: "[Event] Choose Your Landscape Paint Box",
    iconAsset: 'assets/opportunities/items/1000339.webp',
  ),
  1000537: ExchangeItem(
    id: 1000537,
    name: "[Title] Galley Captain",
    iconAsset: 'assets/opportunities/items/1000537.webp',
  ),
  1000538: ExchangeItem(
    id: 1000538,
    name: "[Title] Galley Boatswain",
    iconAsset: 'assets/opportunities/items/1000538.webp',
  ),
  1000539: ExchangeItem(
    id: 1000539,
    name: "[Title] Galley Deckhand",
    iconAsset: 'assets/opportunities/items/1000539.webp',
  ),
  1000540: ExchangeItem(
    id: 1000540,
    name: "[Title] Valor",
    iconAsset: 'assets/opportunities/items/1000540.webp',
  ),
  1000541: ExchangeItem(
    id: 1000541,
    name: "[Title] Volante",
    iconAsset: 'assets/opportunities/items/1000541.webp',
  ),
  1000542: ExchangeItem(
    id: 1000542,
    name: "[Title] Balance",
    iconAsset: 'assets/opportunities/items/1000542.webp',
  ),
  1000543: ExchangeItem(
    id: 1000543,
    name: "[Title] Advance",
    iconAsset: 'assets/opportunities/items/1000543.webp',
  ),
  1000544: ExchangeItem(
    id: 1000544,
    name: "[Title] Panokseon",
    iconAsset: 'assets/opportunities/items/1000544.webp',
  ),
  1000584: ExchangeItem(
    id: 1000584,
    name: "[Event] Radiant Adventure Seal",
    iconAsset: 'assets/opportunities/items/1000584.webp',
  ),
  1000645: ExchangeItem(
    id: 1000645,
    name: "Bundle of 4,000 Cron Stones",
    iconAsset: 'assets/opportunities/items/1000645.webp',
  ),
  1000692: ExchangeItem(
    id: 1000692,
    name: "[Event] Pet Exchange Token",
    iconAsset: 'assets/opportunities/items/1000692.webp',
  ),
  1000708: ExchangeItem(
    id: 1000708,
    name: "[Event] Desert Luminary's Token",
    iconAsset: 'assets/opportunities/items/1000708.webp',
  ),
  1000710: ExchangeItem(
    id: 1000710,
    name: "[Event] Choose Your Destiny Box",
    iconAsset: 'assets/opportunities/items/1000710.webp',
  ),
  1000737: ExchangeItem(
    id: 1000737,
    name: "[Event] Recorded Adventure Seal",
    iconAsset: 'assets/opportunities/items/1000737.webp',
  ),
  1000746: ExchangeItem(
    id: 1000746,
    name: "[Event] Rare Deboreka Support Box",
    iconAsset: 'assets/opportunities/items/1000746.webp',
  ),
  1000808: ExchangeItem(
    id: 1000808,
    name: "[Event] Agent's Seal",
    iconAsset: 'assets/opportunities/items/1000808.webp',
  ),
  1000845: ExchangeItem(
    id: 1000845,
    name: "[Event] Seal of Purification",
    iconAsset: 'assets/opportunities/items/1000845.webp',
  ),
  1000848: ExchangeItem(
    id: 1000848,
    name: "[Event] Purified Devil's Box",
    iconAsset: 'assets/opportunities/items/1000848.webp',
  ),
  1000849: ExchangeItem(
    id: 1000849,
    name: "[Event] Box of Chilling Memories I",
    iconAsset: 'assets/opportunities/items/1000849.webp',
  ),
  1000850: ExchangeItem(
    id: 1000850,
    name: "[Event] Box of Chilling Memories II",
    iconAsset: 'assets/opportunities/items/1000850.webp',
  ),
  1000877: ExchangeItem(
    id: 1000877,
    name: "[Event] Shakatu's Gleaming Chest",
    iconAsset: 'assets/opportunities/items/1000877.webp',
  ),
  1000883: ExchangeItem(
    id: 1000883,
    name: "[Event] Shakatu Merchants Trade Token",
    iconAsset: 'assets/opportunities/items/1000883.webp',
  ),
};
