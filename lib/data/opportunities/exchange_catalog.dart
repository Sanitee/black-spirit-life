import '../../domain/opportunities/exchange_models.dart';
import 'exchange_additional_items.dart';

part 'exchange_wallet_catalog.dart';

const _loml = ExchangeSource(
  'Official Land of the Morning Light exchanges',
  'https://blackdesert.pearlabyss.com/Asia/fr-FR/News/Notice/Detail?_boardNo=3855',
);
const _sangpyeongChest = ExchangeSource(
  'Sangpyeong Coin Chest quest exchange',
  'https://www.blackdesertfoundry.com/sangpyeong-coins-guide/',
);
const _life = ExchangeSource(
  'Official life byproduct exchanges',
  'https://blackdesert.pearlabyss.com/TR/en-US/News/Notice/Detail?_boardNo=16789',
);
const _fairy = ExchangeSource(
  'Official Fairy’s Breath changes · 14 May 2026',
  'https://blackdesert.pearlabyss.com/Asia/en-US/News/Notice/Detail?_boardNo=13195',
);
const _novemberRewards = ExchangeSource(
  'NA/EU patch notes · 26 November 2026',
  'https://www.naeu.playblackdesert.com/en-US/News/Detail?groupContentNo=10869&countryType=en-US',
);
const _boss = ExchangeSource(
  'Official Morning Light Boss Token exchanges',
  'https://blackdesert.pearlabyss.com/Asia/en-us/News/Notice/Detail?_boardNo=12696',
);
const _bossCrystalLimit = ExchangeSource(
  'Official Primordial Crystal exchange limit · 6 August 2026',
  'https://www.naeu.playblackdesert.com/News/Notice/Detail?groupContentNo=10422&countryType=en-US',
);
const _greed = ExchangeSource(
  'Official Dark Spirit’s Greed update · 3 September 2026',
  'https://blackdesert.pearlabyss.com/Asia/en-US/News/Notice/Detail?_boardNo=19773',
);
const _greedLimits = ExchangeSource(
  'Official Dark Spirit’s Greed exchange limits',
  'https://blackdesert.pearlabyss.com/Asia/en-US/News/Notice/Detail?_boardNo=7730',
);
const _greedDesperate = ExchangeSource(
  'Official family limit increase · 30 July 2026',
  'https://blackdesert.pearlabyss.com/Asia/en-US/News/Notice/Detail?_boardNo=19633',
);
const _crow = ExchangeSource(
  'Official Crow Coin Shop update · 21 May 2026',
  'https://blackdesert.pearlabyss.com/TR/en-US/News/Notice/Detail?_boardNo=17846',
);
const _divine = ExchangeSource(
  'Official Divine Coin exchanges · 10 September 2026',
  'https://www.naeu.playblackdesert.com/en-US/News/Detail?countryType=en-US&groupContentNo=10577',
);
const _lakiaro = ExchangeSource(
  'Official Lakiaro exchange costs and weekly limits',
  'https://blackdesert.pearlabyss.com/Asia/en-US/News/Notice/Detail?_boardNo=6446',
);
const _solare = ExchangeSource(
  'Official PC Solare exchanges · 30 April 2026',
  'https://www.sa.playblackdesert.com/es-Mx/News/Detail?groupContentNo=7892',
);
const _glory = ExchangeSource(
  'Official Medal of Glory exchanges · 15 January 2026',
  'https://blackdesert.pearlabyss.com/Asia/en-US/News/Notice/Detail?_boardNo=12775',
);
const _battlefield = ExchangeSource(
  'Official PC Battlefield Token exchange list · 25 June 2026',
  'https://blackdesert.pearlabyss.com/TR/en-US/News/Notice/Detail?_boardNo=19532',
);
const _royalWorkshop = ExchangeSource(
  'Royal Workshop token exchanges',
  'https://www.blackdesertfoundry.com/royal-workshop-guide/',
);
const _courserMaterials = ExchangeSource(
  'Official Royal Fern Root exchanges · 23 July 2026',
  'https://www.naeu.playblackdesert.com/en-US/News/Detail?groupContentNo=10342',
);

/// IDs, names, market eligibility and NPC sell prices come from the reviewed
/// Sep 3/10 PC client, with selected consumable exchanges reviewed on Sep 25.
/// No buyPrice field is used as sale income.
const exchangeItems = <int, ExchangeItem>{
  ...additionalExchangeItems,
  ..._walletItems,
  980202: ExchangeItem(
    id: 980202,
    name: "Seal of the Undying",
    iconAsset: 'assets/opportunities/items/980202.webp',
  ),
  17795: ExchangeItem(
    id: 17795,
    name: "Combat/Skill EXP Exchange Coupon",
    iconAsset: 'assets/opportunities/items/17795.webp',
  ),
  767984: ExchangeItem(
    id: 767984,
    name: "Rare Belongings of an Adventurer",
    iconAsset: 'assets/opportunities/items/767984.webp',
  ),
  761907: ExchangeItem(
    id: 761907,
    name: "Bundle of 1,000 Crow Coins",
    iconAsset: 'assets/opportunities/items/761907.webp',
  ),
  756310: ExchangeItem(
    id: 756310,
    name: "Crow's Sacred Chest",
    iconAsset: 'assets/opportunities/items/756310.webp',
  ),
  1161: ExchangeItem(
    id: 1161,
    name: "Perfume of Charm",
    iconAsset: 'assets/opportunities/items/1161.webp',
    marketable: true,
    vendorSellPrice: 100000,
  ),
  1200: ExchangeItem(
    id: 1200,
    name: "Perfume of Insight",
    iconAsset: 'assets/opportunities/items/1200.webp',
    marketable: true,
    vendorSellPrice: 156540,
  ),
  721062: ExchangeItem(
    id: 721062,
    name: "Crow Coin Bundle",
    iconAsset: 'assets/opportunities/items/721062.webp',
  ),
  65632: ExchangeItem(
    id: 65632,
    name: "Finto's Filling Juice",
    iconAsset: 'assets/opportunities/items/65632.webp',
  ),
  65633: ExchangeItem(
    id: 65633,
    name: "Finto's Sweet Juice",
    iconAsset: 'assets/opportunities/items/65633.webp',
  ),
  65634: ExchangeItem(
    id: 65634,
    name: "Finto's Fresh Juice",
    iconAsset: 'assets/opportunities/items/65634.webp',
  ),
  761321: ExchangeItem(
    id: 761321,
    name: "Morning's Gratitude Token",
    iconAsset: 'assets/opportunities/items/761321.webp',
  ),
  65396: ExchangeItem(
    id: 65396,
    name: 'Seal of Solare',
    iconAsset: 'assets/opportunities/items/65396.webp',
  ),
  42497: ExchangeItem(
    id: 42497,
    name: 'Energy of Lakiaro',
    iconAsset: 'assets/opportunities/items/42497.webp',
  ),
  767325: ExchangeItem(
    id: 767325,
    name: 'Medal of Glory',
    iconAsset: 'assets/opportunities/items/767325.webp',
  ),
  890002: ExchangeItem(
    id: 890002,
    name: 'Battlefield Token',
    iconAsset: 'assets/opportunities/items/890002.webp',
  ),
  821137: ExchangeItem(
    id: 821137,
    name: 'Refined Feast',
    iconAsset: 'assets/opportunities/items/821137.webp',
    marketable: true,
  ),
  821139: ExchangeItem(
    id: 821139,
    name: 'Assorted Tteok',
    iconAsset: 'assets/opportunities/items/821139.webp',
    marketable: true,
  ),
  821141: ExchangeItem(
    id: 821141,
    name: 'Tricolor Namul',
    iconAsset: 'assets/opportunities/items/821141.webp',
    marketable: true,
  ),
  821143: ExchangeItem(
    id: 821143,
    name: 'Gujeolpan',
    iconAsset: 'assets/opportunities/items/821143.webp',
    marketable: true,
  ),
  821145: ExchangeItem(
    id: 821145,
    name: 'Mellow Herbal Medicine',
    iconAsset: 'assets/opportunities/items/821145.webp',
    marketable: true,
  ),
  575: ExchangeItem(
    id: 575,
    name: 'Whale Tendon Potion',
    iconAsset: 'assets/opportunities/items/575.webp',
    marketable: true,
    vendorSellPrice: 9000,
  ),
  576: ExchangeItem(
    id: 576,
    name: 'Superior Whale Tendon Potion',
    iconAsset: 'assets/opportunities/items/576.webp',
    marketable: true,
    vendorSellPrice: 12000,
  ),
  732: ExchangeItem(
    id: 732,
    name: 'Whale Tendon Elixir',
    iconAsset: 'assets/opportunities/items/732.webp',
    marketable: true,
    vendorSellPrice: 20000,
  ),
  733: ExchangeItem(
    id: 733,
    name: 'Tough Whale Tendon Elixir',
    iconAsset: 'assets/opportunities/items/733.webp',
    marketable: true,
    vendorSellPrice: 30000,
  ),
  735: ExchangeItem(
    id: 735,
    name: 'Perfume of Swiftness',
    iconAsset: 'assets/opportunities/items/735.webp',
    marketable: true,
    vendorSellPrice: 154908,
  ),
  748: ExchangeItem(
    id: 748,
    name: 'Perfume of Khalk',
    iconAsset: 'assets/opportunities/items/748.webp',
    marketable: true,
    vendorSellPrice: 156540,
  ),
  771: ExchangeItem(
    id: 771,
    name: 'Perfume of Deep Sea',
    iconAsset: 'assets/opportunities/items/771.webp',
    marketable: true,
    vendorSellPrice: 68540,
  ),
  1178: ExchangeItem(
    id: 1178,
    name: 'Corrupt Oil of Immortality',
    iconAsset: 'assets/opportunities/items/1178.webp',
    marketable: true,
    vendorSellPrice: 20000,
  ),
  65401: ExchangeItem(
    id: 65401,
    name: 'Box of 3 Whale Tendon Potions',
    iconAsset: 'assets/opportunities/items/65401.webp',
  ),
  750490: ExchangeItem(
    id: 750490,
    name: "[Event] Lara's Warm Black Tea",
    iconAsset: 'assets/opportunities/items/750490.webp',
  ),
  980170: ExchangeItem(
    id: 980170,
    name: 'Divine Coin',
    iconAsset: 'assets/opportunities/items/980170.webp',
  ),
  821344: ExchangeItem(
    id: 821344,
    name: 'Gluttony Crystal',
    iconAsset: 'assets/opportunities/items/821344.png',
    marketable: true,
    vendorSellPrice: 250000,
  ),
  821347: ExchangeItem(
    id: 821347,
    name: 'Sycraia Shard',
    iconAsset: 'assets/opportunities/items/821347.png',
    marketable: true,
    vendorSellPrice: 250000,
  ),
  821182: ExchangeItem(
    id: 821182,
    name: 'Gem of Void',
    iconAsset: 'assets/opportunities/items/821182.png',
    marketable: true,
    vendorSellPrice: 250000,
  ),
  1019: ExchangeItem(
    id: 1019,
    name: "Golden Seal - [Imperial Fishing]",
    iconAsset: 'assets/opportunities/items/1019.webp',
  ),
  4988: ExchangeItem(
    id: 4988,
    name: "Black Essence: Addis",
    iconAsset: 'assets/opportunities/items/4988.webp',
  ),
  4995: ExchangeItem(
    id: 4995,
    name: "Black Essence: Carmae",
    iconAsset: 'assets/opportunities/items/4995.webp',
  ),
  44164: ExchangeItem(
    id: 44164,
    name: "Gold Key",
    iconAsset: 'assets/opportunities/items/44164.webp',
    marketable: true,
    vendorSellPrice: 5000,
  ),
  49705: ExchangeItem(
    id: 49705,
    name: "Epheria Sailboat: Brass Figurehead",
    iconAsset: 'assets/opportunities/items/49705.webp',
    vendorSellPrice: 2500000,
  ),
  49706: ExchangeItem(
    id: 49706,
    name: "Epheria Sailboat: Enhanced Plating",
    iconAsset: 'assets/opportunities/items/49706.webp',
    vendorSellPrice: 2750000,
  ),
  49707: ExchangeItem(
    id: 49707,
    name: "Epheria Sailboat: Julia Cannon",
    iconAsset: 'assets/opportunities/items/49707.webp',
    vendorSellPrice: 2500000,
  ),
  49708: ExchangeItem(
    id: 49708,
    name: "Epheria Sailboat: High Winds Sail",
    iconAsset: 'assets/opportunities/items/49708.webp',
    vendorSellPrice: 2000000,
  ),
  49717: ExchangeItem(
    id: 49717,
    name: "Epheria Frigate: White Horn Figurehead",
    iconAsset: 'assets/opportunities/items/49717.webp',
    vendorSellPrice: 3750000,
  ),
  49718: ExchangeItem(
    id: 49718,
    name: "Epheria Frigate: Light Plating",
    iconAsset: 'assets/opportunities/items/49718.webp',
    vendorSellPrice: 4125000,
  ),
  49719: ExchangeItem(
    id: 49719,
    name: "Epheria Frigate: Lillia Cannon",
    iconAsset: 'assets/opportunities/items/49719.webp',
    vendorSellPrice: 3750000,
  ),
  49720: ExchangeItem(
    id: 49720,
    name: "Epheria Frigate: Red Breeze Sail",
    iconAsset: 'assets/opportunities/items/49720.webp',
    vendorSellPrice: 3000000,
  ),
  705052: ExchangeItem(
    id: 705052,
    name: "Manos Fisher's Clothes",
    iconAsset: 'assets/opportunities/items/705052.webp',
    marketable: true,
    vendorSellPrice: 1000000,
  ),
  9727: ExchangeItem(
    id: 9727,
    name: "Great Ocean Oil",
    iconAsset: 'assets/opportunities/items/9727.webp',
    marketable: true,
    vendorSellPrice: 150000,
  ),
  9729: ExchangeItem(
    id: 9729,
    name: "Blue Whale Tendon",
    iconAsset: 'assets/opportunities/items/9729.webp',
    marketable: true,
    vendorSellPrice: 10000,
  ),
  756056: ExchangeItem(
    id: 756056,
    name: "Sea Monster's Bizarre Fang",
    iconAsset: 'assets/opportunities/items/756056.webp',
    vendorSellPrice: 300000,
  ),
  734: ExchangeItem(
    id: 734,
    name: "Perfume of Courage",
    iconAsset: 'assets/opportunities/items/734.webp',
    marketable: true,
    vendorSellPrice: 156540,
  ),
  15626: ExchangeItem(
    id: 15626,
    name: "Black Spirit Crystal",
    iconAsset: 'assets/opportunities/items/15626.webp',
    marketable: true,
    vendorSellPrice: 358000,
  ),
  15627: ExchangeItem(
    id: 15627,
    name: "Awakened Spirit's Crystal",
    iconAsset: 'assets/opportunities/items/15627.webp',
    marketable: true,
    vendorSellPrice: 358000,
  ),
  15654: ExchangeItem(
    id: 15654,
    name: "Valtarra Spirit's Crystal",
    iconAsset: 'assets/opportunities/items/15654.webp',
    marketable: true,
    vendorSellPrice: 358000,
  ),
  17572: ExchangeItem(
    id: 17572,
    name: "Item Collection Increase Scroll",
    iconAsset: 'assets/opportunities/items/17572.webp',
  ),
  17899: ExchangeItem(
    id: 17899,
    name: "Advice of Valks (+100)",
    iconAsset: 'assets/opportunities/items/17899.webp',
  ),
  45162: ExchangeItem(
    id: 45162,
    name: "Old Moon Alchemy Catalyst",
    iconAsset: 'assets/opportunities/items/45162.webp',
    vendorSellPrice: 350000,
  ),
  47594: ExchangeItem(
    id: 47594,
    name: "Grand Prix Vera's Scroll",
    iconAsset: 'assets/opportunities/items/47594.webp',
  ),
  721044: ExchangeItem(
    id: 721044,
    name: "Specter's Energy",
    iconAsset: 'assets/opportunities/items/721044.webp',
    vendorSellPrice: 30000000,
  ),
  761801: ExchangeItem(
    id: 761801,
    name: "Desperate Crystal of Origin",
    iconAsset: 'assets/opportunities/items/761801.webp',
    vendorSellPrice: 10000000,
  ),
  3: ExchangeItem(
    id: 3,
    name: "Gold Bar 10G",
    iconAsset: 'assets/opportunities/items/3.webp',
    vendorSellPrice: 1000000,
  ),
  10: ExchangeItem(
    id: 10,
    name: "Crow Coin",
    iconAsset: 'assets/opportunities/items/10.webp',
  ),
  1017: ExchangeItem(
    id: 1017,
    name: "Golden Seal - [Imperial Cuisine]",
    iconAsset: 'assets/opportunities/items/1017.webp',
  ),
  1018: ExchangeItem(
    id: 1018,
    name: "Golden Seal - [Imperial Alchemy]",
    iconAsset: 'assets/opportunities/items/1018.webp',
  ),
  1020: ExchangeItem(
    id: 1020,
    name: "Golden Seal - [Imperial Training]",
    iconAsset: 'assets/opportunities/items/1020.webp',
  ),
  3743: ExchangeItem(
    id: 3743,
    name: "Supreme Cooking Utensil",
    iconAsset: 'assets/opportunities/items/3743.webp',
    vendorSellPrice: 84000,
  ),
  3744: ExchangeItem(
    id: 3744,
    name: "Supreme Alchemy Tool",
    iconAsset: 'assets/opportunities/items/3744.webp',
    vendorSellPrice: 84000,
  ),
  4918: ExchangeItem(
    id: 4918,
    name: "Magical Shard",
    iconAsset: 'assets/opportunities/items/4918.webp',
    marketable: true,
    vendorSellPrice: 20000,
  ),
  4992: ExchangeItem(
    id: 4992,
    name: "Black Essence: Cobelinus",
    iconAsset: 'assets/opportunities/items/4992.webp',
  ),
  4993: ExchangeItem(
    id: 4993,
    name: "Black Essence: Viper",
    iconAsset: 'assets/opportunities/items/4993.webp',
  ),
  4994: ExchangeItem(
    id: 4994,
    name: "Black Essence: Hystria",
    iconAsset: 'assets/opportunities/items/4994.webp',
  ),
  5861: ExchangeItem(
    id: 5861,
    name: "Sunset Dyed Wool",
    iconAsset: 'assets/opportunities/items/5861.webp',
    marketable: true,
    vendorSellPrice: 5000,
  ),
  5862: ExchangeItem(
    id: 5862,
    name: "Scorched Fragment",
    iconAsset: 'assets/opportunities/items/5862.webp',
    marketable: true,
    vendorSellPrice: 5000,
  ),
  8071: ExchangeItem(
    id: 8071,
    name: "Courser Training Reward Box",
    iconAsset: 'assets/opportunities/items/8071.webp',
  ),
  8072: ExchangeItem(
    id: 8072,
    name: "Imperial Trace Box",
    iconAsset: 'assets/opportunities/items/8072.webp',
  ),
  9064: ExchangeItem(
    id: 9064,
    name: "Egg",
    iconAsset: 'assets/opportunities/items/9064.webp',
    marketable: true,
    vendorSellPrice: 30,
  ),
  15616: ExchangeItem(
    id: 15616,
    name: "Ancient Magic Crystal of Nature - Adamantine",
    iconAsset: 'assets/opportunities/items/15616.webp',
    marketable: true,
    vendorSellPrice: 35800,
  ),
  15712: ExchangeItem(
    id: 15712,
    name: "Ancient Magic Crystal of Nature - Fighting Spirit",
    iconAsset: 'assets/opportunities/items/15712.webp',
    marketable: true,
    vendorSellPrice: 35800,
  ),
  15714: ExchangeItem(
    id: 15714,
    name: "Ancient Magic Crystal of Nature - Giant",
    iconAsset: 'assets/opportunities/items/15714.webp',
    marketable: true,
    vendorSellPrice: 35800,
  ),
  16069: ExchangeItem(
    id: 16069,
    name: "Storm Horse Gear Box",
    iconAsset: 'assets/opportunities/items/16069.webp',
  ),
  16080: ExchangeItem(
    id: 16080,
    name: "Cron Stone",
    iconAsset: 'assets/opportunities/items/16080.webp',
  ),
  16181: ExchangeItem(
    id: 16181,
    name: "Spellbound Tool Box",
    iconAsset: 'assets/opportunities/items/16181.webp',
  ),
  16479: ExchangeItem(
    id: 16479,
    name: "Manos Hoe",
    iconAsset: 'assets/opportunities/items/16479.webp',
    marketable: true,
    vendorSellPrice: 1000000,
  ),
  16482: ExchangeItem(
    id: 16482,
    name: "Manos Fluid Collector",
    iconAsset: 'assets/opportunities/items/16482.webp',
    marketable: true,
    vendorSellPrice: 1000000,
  ),
  16486: ExchangeItem(
    id: 16486,
    name: "Manos Tanning Knife",
    iconAsset: 'assets/opportunities/items/16486.webp',
    marketable: true,
    vendorSellPrice: 1000000,
  ),
  16487: ExchangeItem(
    id: 16487,
    name: "Manos Butcher Knife",
    iconAsset: 'assets/opportunities/items/16487.webp',
    marketable: true,
    vendorSellPrice: 1000000,
  ),
  17849: ExchangeItem(
    id: 17849,
    name: "Advice of Valks (+50)",
    iconAsset: 'assets/opportunities/items/17849.webp',
  ),
  40258: ExchangeItem(
    id: 40258,
    name: "Black Spirit's Claw Piece",
    iconAsset: 'assets/opportunities/items/40258.webp',
    marketable: true,
  ),
  40752: ExchangeItem(
    id: 40752,
    name: "Katzvariak's Venom",
    iconAsset: 'assets/opportunities/items/40752.webp',
  ),
  40754: ExchangeItem(
    id: 40754,
    name: "Valtarra's Memory",
    iconAsset: 'assets/opportunities/items/40754.webp',
  ),
  40756: ExchangeItem(
    id: 40756,
    name: "Narc's Solace",
    iconAsset: 'assets/opportunities/items/40756.webp',
  ),
  40758: ExchangeItem(
    id: 40758,
    name: "Tranquil Tinniolum",
    iconAsset: 'assets/opportunities/items/40758.webp',
  ),
  40760: ExchangeItem(
    id: 40760,
    name: "Blood Wolf's Oath",
    iconAsset: 'assets/opportunities/items/40760.webp',
  ),
  40762: ExchangeItem(
    id: 40762,
    name: "Dragon's Fang",
    iconAsset: 'assets/opportunities/items/40762.webp',
  ),
  42435: ExchangeItem(
    id: 42435,
    name: "Latent Boss Aura",
    iconAsset: 'assets/opportunities/items/42435.webp',
  ),
  44195: ExchangeItem(
    id: 44195,
    name: "Memory Fragment",
    iconAsset: 'assets/opportunities/items/44195.webp',
    marketable: true,
  ),
  50006: ExchangeItem(
    id: 50006,
    name: "Registration: Light Brown Camel",
    iconAsset: 'assets/opportunities/items/50006.webp',
    marketable: true,
    vendorSellPrice: 6000,
  ),
  50018: ExchangeItem(
    id: 50018,
    name: "Registration: Deep Brown Camel",
    iconAsset: 'assets/opportunities/items/50018.webp',
    marketable: true,
    vendorSellPrice: 6000,
  ),
  50801: ExchangeItem(
    id: 50801,
    name: "Krogdalo's Origin Stone",
    iconAsset: 'assets/opportunities/items/50801.webp',
    marketable: true,
    vendorSellPrice: 1000000,
  ),
  50802: ExchangeItem(
    id: 50802,
    name: "Swaying Wind Shard",
    iconAsset: 'assets/opportunities/items/50802.webp',
    marketable: true,
    vendorSellPrice: 25000,
  ),
  50803: ExchangeItem(
    id: 50803,
    name: "Rumbling Earth Shard",
    iconAsset: 'assets/opportunities/items/50803.webp',
    marketable: true,
    vendorSellPrice: 25000,
  ),
  52506: ExchangeItem(
    id: 52506,
    name: "Granverre Feather Champron",
    iconAsset: 'assets/opportunities/items/52506.webp',
    marketable: true,
    vendorSellPrice: 1200000,
  ),
  52606: ExchangeItem(
    id: 52606,
    name: "Granverre Leather Barding",
    iconAsset: 'assets/opportunities/items/52606.webp',
    marketable: true,
    vendorSellPrice: 1500000,
  ),
  52706: ExchangeItem(
    id: 52706,
    name: "Granverre Leather Saddle",
    iconAsset: 'assets/opportunities/items/52706.webp',
    marketable: true,
    vendorSellPrice: 1500000,
  ),
  52806: ExchangeItem(
    id: 52806,
    name: "Granverre Leather Stirrups",
    iconAsset: 'assets/opportunities/items/52806.webp',
    marketable: true,
    vendorSellPrice: 1200000,
  ),
  52906: ExchangeItem(
    id: 52906,
    name: "Granverre Metal Horseshoe",
    iconAsset: 'assets/opportunities/items/52906.webp',
    marketable: true,
    vendorSellPrice: 1000000,
  ),
  66191: ExchangeItem(
    id: 66191,
    name: "Powder of Ascension",
    iconAsset: 'assets/opportunities/items/66191.webp',
    vendorSellPrice: 1000000,
  ),
  705015: ExchangeItem(
    id: 705015,
    name: "Manos Trainer's Clothes",
    iconAsset: 'assets/opportunities/items/705015.webp',
    marketable: true,
    vendorSellPrice: 1000000,
  ),
  705037: ExchangeItem(
    id: 705037,
    name: "Manos Cook's Clothes",
    iconAsset: 'assets/opportunities/items/705037.webp',
    marketable: true,
    vendorSellPrice: 1000000,
  ),
  705047: ExchangeItem(
    id: 705047,
    name: "Manos Alchemist's Clothes",
    iconAsset: 'assets/opportunities/items/705047.webp',
    marketable: true,
    vendorSellPrice: 1000000,
  ),
  705156: ExchangeItem(
    id: 705156,
    name: "Manos Riding Crop",
    iconAsset: 'assets/opportunities/items/705156.webp',
    marketable: true,
    vendorSellPrice: 1000000,
  ),
  721003: ExchangeItem(
    id: 721003,
    name: "Caphras Stone",
    iconAsset: 'assets/opportunities/items/721003.webp',
    marketable: true,
    vendorSellPrice: 300000,
  ),
  752023: ExchangeItem(
    id: 752023,
    name: "Mass of Pure Magic",
    iconAsset: 'assets/opportunities/items/752023.webp',
    vendorSellPrice: 51000,
  ),
  752066: ExchangeItem(
    id: 752066,
    name: "Box of 20 Caphras Stones",
    iconAsset: 'assets/opportunities/items/752066.webp',
  ),
  752067: ExchangeItem(
    id: 752067,
    name: "Box of 20 Cron Stones",
    iconAsset: 'assets/opportunities/items/752067.webp',
  ),
  752068: ExchangeItem(
    id: 752068,
    name: "Box of 20 Memory Fragments",
    iconAsset: 'assets/opportunities/items/752068.webp',
  ),
  752530: ExchangeItem(
    id: 752530,
    name: "Atanis' Element",
    iconAsset: 'assets/opportunities/items/752530.webp',
  ),
  756001: ExchangeItem(
    id: 756001,
    name: "Tidal Black Stone",
    iconAsset: 'assets/opportunities/items/756001.webp',
  ),
  757030: ExchangeItem(
    id: 757030,
    name: "Stonetail Tonic",
    iconAsset: 'assets/opportunities/items/757030.webp',
    vendorSellPrice: 10000,
  ),
  757032: ExchangeItem(
    id: 757032,
    name: "Stonetail Wind's Meal",
    iconAsset: 'assets/opportunities/items/757032.webp',
    marketable: true,
    vendorSellPrice: 100000,
  ),
  767887: ExchangeItem(
    id: 767887,
    name: "Dark Spirit's Greed",
    iconAsset: 'assets/opportunities/items/767887.webp',
  ),
  890054: ExchangeItem(
    id: 890054,
    name: "Box of 20 Tidal Black Stones",
    iconAsset: 'assets/opportunities/items/890054.webp',
  ),
  890055: ExchangeItem(
    id: 890055,
    name: "Blue Sea Crystal Box",
    iconAsset: 'assets/opportunities/items/890055.webp',
  ),
  16001: ExchangeItem(
    id: 16001,
    name: 'Black Stone',
    iconAsset: 'assets/opportunities/items/16001.webp',
    marketable: true,
    vendorSellPrice: 13500,
  ),
  4: ExchangeItem(
    id: 4,
    name: "Gold Bar 100G",
    iconAsset: 'assets/opportunities/items/4.webp',
    vendorSellPrice: 10000000,
  ),
  3749: ExchangeItem(
    id: 3749,
    name: "Morning Light Traditional Cooking Utensil",
    iconAsset: 'assets/opportunities/items/3749.webp',
    marketable: true,
    vendorSellPrice: 63000,
  ),
  3750: ExchangeItem(
    id: 3750,
    name: "Morning Light Traditional Alchemy Tool",
    iconAsset: 'assets/opportunities/items/3750.webp',
    marketable: true,
    vendorSellPrice: 63000,
  ),
  4006: ExchangeItem(
    id: 4006,
    name: "Rough Stone",
    iconAsset: 'assets/opportunities/items/4006.webp',
    marketable: true,
    vendorSellPrice: 40,
  ),
  4605: ExchangeItem(
    id: 4605,
    name: "Log",
    iconAsset: 'assets/opportunities/items/4605.webp',
    marketable: true,
    vendorSellPrice: 40,
  ),
  4801: ExchangeItem(
    id: 4801,
    name: "Powder of Darkness",
    iconAsset: 'assets/opportunities/items/4801.webp',
    marketable: true,
    vendorSellPrice: 500,
  ),
  4802: ExchangeItem(
    id: 4802,
    name: "Powder of Flame",
    iconAsset: 'assets/opportunities/items/4802.webp',
    marketable: true,
    vendorSellPrice: 501,
  ),
  4803: ExchangeItem(
    id: 4803,
    name: "Powder of Rifts",
    iconAsset: 'assets/opportunities/items/4803.webp',
    marketable: true,
    vendorSellPrice: 502,
  ),
  4804: ExchangeItem(
    id: 4804,
    name: "Powder of Earth",
    iconAsset: 'assets/opportunities/items/4804.webp',
    marketable: true,
    vendorSellPrice: 503,
  ),
  4805: ExchangeItem(
    id: 4805,
    name: "Powder of Time",
    iconAsset: 'assets/opportunities/items/4805.webp',
    marketable: true,
    vendorSellPrice: 504,
  ),
  4910: ExchangeItem(
    id: 4910,
    name: "Grade 3 Weapon Reform Stone",
    iconAsset: 'assets/opportunities/items/4910.webp',
    vendorSellPrice: 18000,
  ),
  4911: ExchangeItem(
    id: 4911,
    name: "Grade 3 Armor Reform Stone",
    iconAsset: 'assets/opportunities/items/4911.webp',
    vendorSellPrice: 18000,
  ),
  4998: ExchangeItem(
    id: 4998,
    name: "Sharp Black Crystal Shard",
    iconAsset: 'assets/opportunities/items/4998.webp',
    marketable: true,
    vendorSellPrice: 60000,
  ),
  4999: ExchangeItem(
    id: 4999,
    name: "Black Gem Fragment",
    iconAsset: 'assets/opportunities/items/4999.webp',
    marketable: true,
    vendorSellPrice: 10000,
  ),
  5205: ExchangeItem(
    id: 5205,
    name: "Fruit of Nature",
    iconAsset: 'assets/opportunities/items/5205.webp',
    marketable: true,
    vendorSellPrice: 960,
  ),
  5301: ExchangeItem(
    id: 5301,
    name: "Clear Liquid Reagent",
    iconAsset: 'assets/opportunities/items/5301.webp',
    marketable: true,
    vendorSellPrice: 160,
  ),
  5439: ExchangeItem(
    id: 5439,
    name: "Wild Grass",
    iconAsset: 'assets/opportunities/items/5439.webp',
    marketable: true,
    vendorSellPrice: 100,
  ),
  5960: ExchangeItem(
    id: 5960,
    name: "Trace of Nature",
    iconAsset: 'assets/opportunities/items/5960.webp',
    marketable: true,
    vendorSellPrice: 500,
  ),
  6717: ExchangeItem(
    id: 6717,
    name: "Special Pepper Seed",
    iconAsset: 'assets/opportunities/items/6717.webp',
    marketable: true,
    vendorSellPrice: 9588,
  ),
  9065: ExchangeItem(
    id: 9065,
    name: "Milk",
    iconAsset: 'assets/opportunities/items/9065.webp',
    marketable: true,
    vendorSellPrice: 30,
  ),
  9213: ExchangeItem(
    id: 9213,
    name: "Beer",
    iconAsset: 'assets/opportunities/items/9213.webp',
    marketable: true,
    vendorSellPrice: 86,
  ),
  9733: ExchangeItem(
    id: 9733,
    name: "Shining Powder",
    iconAsset: 'assets/opportunities/items/9733.webp',
    marketable: true,
    vendorSellPrice: 6000,
  ),
  9780: ExchangeItem(
    id: 9780,
    name: "Witch's Delicacy",
    iconAsset: 'assets/opportunities/items/9780.webp',
    vendorSellPrice: 20000,
  ),
  9781: ExchangeItem(
    id: 9781,
    name: "Mysterious Catalyst",
    iconAsset: 'assets/opportunities/items/9781.webp',
    vendorSellPrice: 20000,
  ),
  9795: ExchangeItem(
    id: 9795,
    name: "Blush Leaf",
    iconAsset: 'assets/opportunities/items/9795.webp',
    vendorSellPrice: 20000,
  ),
  9796: ExchangeItem(
    id: 9796,
    name: "Discarded Glass Bottle",
    iconAsset: 'assets/opportunities/items/9796.webp',
    vendorSellPrice: 20000,
  ),
  9799: ExchangeItem(
    id: 9799,
    name: "Wildspark",
    iconAsset: 'assets/opportunities/items/9799.webp',
    vendorSellPrice: 20000,
  ),
  12930: ExchangeItem(
    id: 12930,
    name: "Crio's Sturdy Fishing Chair (7 Days)",
    iconAsset: 'assets/opportunities/items/12930.webp',
  ),
  15729: ExchangeItem(
    id: 15729,
    name: "Bonghwang's Fragment",
    iconAsset: 'assets/opportunities/items/15729.webp',
    marketable: true,
  ),
  15731: ExchangeItem(
    id: 15731,
    name: "Haetae's Fragment",
    iconAsset: 'assets/opportunities/items/15731.webp',
    marketable: true,
  ),
  15734: ExchangeItem(
    id: 15734,
    name: "Girin's Fragment",
    iconAsset: 'assets/opportunities/items/15734.webp',
    marketable: true,
  ),
  18474: ExchangeItem(
    id: 18474,
    name: "Fairy's Blessing",
    iconAsset: 'assets/opportunities/items/18474.webp',
  ),
  44165: ExchangeItem(
    id: 44165,
    name: "Silver Key",
    iconAsset: 'assets/opportunities/items/44165.webp',
    marketable: true,
    vendorSellPrice: 2000,
  ),
  44186: ExchangeItem(
    id: 44186,
    name: "Hunter's Seal",
    iconAsset: 'assets/opportunities/items/44186.webp',
  ),
  44328: ExchangeItem(
    id: 44328,
    name: "Peridot Petal",
    iconAsset: 'assets/opportunities/items/44328.webp',
  ),
  50804: ExchangeItem(
    id: 50804,
    name: "Stonetail Fodder",
    iconAsset: 'assets/opportunities/items/50804.webp',
    marketable: true,
    vendorSellPrice: 50000,
  ),
  50806: ExchangeItem(
    id: 50806,
    name: "Spirit Pouch of Ferocious Beast",
    iconAsset: 'assets/opportunities/items/50806.webp',
    marketable: true,
    vendorSellPrice: 50000,
  ),
  50808: ExchangeItem(
    id: 50808,
    name: "Rainbow Gem Fruit",
    iconAsset: 'assets/opportunities/items/50808.webp',
    marketable: true,
    vendorSellPrice: 50000,
  ),
  50809: ExchangeItem(
    id: 50809,
    name: "Breezy Conch Seaweed",
    iconAsset: 'assets/opportunities/items/50809.webp',
    marketable: true,
    vendorSellPrice: 50000,
  ),
  50810: ExchangeItem(
    id: 50810,
    name: 'Deep Blue Hoof Root',
    iconAsset: 'assets/opportunities/items/50810.png',
    marketable: true,
    vendorSellPrice: 50000,
  ),
  54031: ExchangeItem(
    id: 54031,
    name: "Laila's Petal",
    iconAsset: 'assets/opportunities/items/54031.webp',
    vendorSellPrice: 500000,
  ),
  54033: ExchangeItem(
    id: 54033,
    name: "Sealed Fairy Wings",
    iconAsset: 'assets/opportunities/items/54033.webp',
    vendorSellPrice: 1000000,
  ),
  64853: ExchangeItem(
    id: 64853,
    name: "Artisan Dokkebi Worker (Dalbeol Village)",
    iconAsset: 'assets/opportunities/items/64853.webp',
  ),
  64857: ExchangeItem(
    id: 64857,
    name: "Artisan Shellfolk Worker (Dalbeol Village)",
    iconAsset: 'assets/opportunities/items/64857.webp',
  ),
  64861: ExchangeItem(
    id: 64861,
    name: "Artisan Dolswe Worker (Dalbeol Village)",
    iconAsset: 'assets/opportunities/items/64861.webp',
  ),
  65267: ExchangeItem(
    id: 65267,
    name: "Embers of Hongik",
    iconAsset: 'assets/opportunities/items/65267.webp',
    vendorSellPrice: 1000000,
  ),
  66771: ExchangeItem(
    id: 66771,
    name: "Sangpyeong Coin",
    iconAsset: 'assets/opportunities/items/66771.webp',
  ),
  66783: ExchangeItem(
    id: 66783,
    name: "Sangpyeong Coin Chest",
    iconAsset: 'assets/opportunities/items/66783.webp',
  ),
  761952: ExchangeItem(
    id: 761952,
    name: "Morning Light Boss Token",
    iconAsset: 'assets/opportunities/items/761952.webp',
  ),
  767079: ExchangeItem(
    id: 767079,
    name: "Embers of the Primordial",
    iconAsset: 'assets/opportunities/items/767079.webp',
    vendorSellPrice: 1000000,
  ),
  820014: ExchangeItem(
    id: 820014,
    name: "Dormant Fairy's Breath",
    iconAsset: 'assets/opportunities/items/820014.webp',
    vendorSellPrice: 20000,
  ),
  820022: ExchangeItem(
    id: 820022,
    name: "Sturdy Forest Tread",
    iconAsset: 'assets/opportunities/items/820022.webp',
    marketable: true,
    vendorSellPrice: 50000,
  ),
  820035: ExchangeItem(
    id: 820035,
    name: "Crystal of Harmony",
    iconAsset: 'assets/opportunities/items/820035.webp',
    vendorSellPrice: 50000,
  ),
  820036: ExchangeItem(
    id: 820036,
    name: "Forest Crystal",
    iconAsset: 'assets/opportunities/items/820036.webp',
    vendorSellPrice: 50000,
  ),
  820139: ExchangeItem(
    id: 820139,
    name: "Live Meat",
    iconAsset: 'assets/opportunities/items/820139.webp',
  ),
  820140: ExchangeItem(
    id: 820140,
    name: "Strange and Beautiful Rice",
    iconAsset: 'assets/opportunities/items/820140.webp',
  ),
  820141: ExchangeItem(
    id: 820141,
    name: "Iridescent Maehwa",
    iconAsset: 'assets/opportunities/items/820141.webp',
  ),
  820143: ExchangeItem(
    id: 820143,
    name: "Strange and Beautiful Herb",
    iconAsset: 'assets/opportunities/items/820143.webp',
  ),
  820893: ExchangeItem(
    id: 820893,
    name: "Finely Polished Pine Plywood",
    iconAsset: 'assets/opportunities/items/820893.webp',
    vendorSellPrice: 1,
  ),
  820935: ExchangeItem(
    id: 820935,
    name: "Primordial Crystal",
    iconAsset: 'assets/opportunities/items/820935.webp',
    marketable: true,
  ),
  821371: ExchangeItem(
    id: 821371,
    name: "Fairy's Breath",
    iconAsset: 'assets/opportunities/items/821371.webp',
    vendorSellPrice: 20000,
  ),
};

ExchangeSource _itemSource(int id) =>
    ExchangeSource('Current item details', 'https://bdocodex.com/us/item/$id/');

ExchangeRoute _route(
  String id,
  int input,
  int outputId,
  int output,
  String location, {
  ExchangeLimit limit = const ExchangeLimit.repeatable(),
  List<String> requirements = const [],
  List<String> notes = const [],
  List<ExchangeSource> sources = const [],
  int? containerItemId,
}) => ExchangeRoute(
  id: id,
  inputCount: input,
  rewards: [ExchangeReward.item(exchangeItems[outputId]!, quantity: output)],
  location: location,
  limit: limit,
  requirements: requirements,
  notes: notes,
  sources: sources,
  rewardContainer: containerItemId == null
      ? null
      : exchangeItems[containerItemId],
);

ExchangeRoute _experience(
  String id,
  int input,
  String skill,
  String location,
) => ExchangeRoute(
  id: id,
  inputCount: input,
  rewards: [
    const ExchangeReward.utility('Contribution EXP', quantity: 900),
    ExchangeReward.utility('$skill EXP', quantity: 30),
  ],
  location: location,
  notes: const ['Experience is useful, but is not silver income.'],
);

ExchangeCurrency _currency({
  required String id,
  required int itemId,
  required String activity,
  required List<ExchangeRoute> routes,
  List<String> notes = const [],
  List<ExchangeSource> sources = const [],
  ExchangeSource? identitySource,
  bool legacy = false,
  DateTime? availableBefore,
}) {
  final item = exchangeItems[itemId]!;
  return ExchangeCurrency(
    id: id,
    item: item,
    sourceActivity: activity,
    legacy: legacy,
    availableBefore: availableBefore,
    routes: List.unmodifiable([
      ...routes,
      if (item.vendorSellPrice != null)
        ExchangeRoute(
          id: '$id-vendor',
          inputCount: 1,
          rewards: [ExchangeReward.item(item)],
          location: 'NPC shop',
          directVendorSale: true,
          notes: const ['Sell the currency itself. No Marketplace tax.'],
        ),
    ]),
    notes: notes,
    sources: List.unmodifiable([
      identitySource ?? _itemSource(itemId),
      ...sources,
    ]),
  );
}

ExchangeRoute _worker(String species, int iconId, String npc) => ExchangeRoute(
  id: 'sangpyeong-${species.toLowerCase()}-worker',
  inputCount: 300,
  rewards: [
    ExchangeReward.utility(
      'Artisan $species Worker Contract',
      utilityIconAsset: exchangeItems[iconId]!.iconAsset,
    ),
  ],
  location: npc,
  limit: const ExchangeLimit.oncePerFamily(),
  notes: const [
    'Choose a worker for Dalbeol Village, Moodle Village or Byeot County.',
    'The three towns are choices, not three worker rewards.',
    'Also gives 100 Contribution EXP.',
  ],
);

/// Reviewed exchange options, not a claim to cover every event token or shop
/// in the game. See the source review for explicit exclusions.
final List<ExchangeCurrency> _allExchangeCurrencies = List.unmodifiable([
  _currency(
    id: 'sangpyeong',
    itemId: 66771,
    activity:
        'Land of the Morning Light quests and Black Shrine rewards. Take coins from inventory to the NPC listed for your reward.',
    sources: [_loml],
    notes: const [
      'Each row is a separate choice.',
      'Black Shrine reward limits do not limit these repeatable exchanges.',
      'Coin Chests are a separate item; the chest exchange is listed separately.',
    ],
    routes: [
      _route(
        'sangpyeong-harmony',
        2000,
        820035,
        1,
        'Hyunyong · Moodle Village',
      ),
      _route('sangpyeong-girin', 1500, 15734, 1, 'Hyunyong · Moodle Village'),
      _route(
        'sangpyeong-bonghwang',
        1500,
        15729,
        1,
        'Hyunyong · Moodle Village',
      ),
      _route('sangpyeong-haetae', 1500, 15731, 1, 'Hyunyong · Moodle Village'),
      _route('sangpyeong-forest', 1000, 820036, 1, 'Hyunyong · Moodle Village'),
      _route(
        'sangpyeong-live-meat',
        500,
        820139,
        1,
        'Wolim, Maksoon or Ahryung · Land of the Morning Light',
      ),
      _route(
        'sangpyeong-cooking-tool',
        100,
        3749,
        1,
        'Wolim, Maksoon or Ahryung · Land of the Morning Light',
      ),
      _route(
        'sangpyeong-maehwa',
        50,
        820141,
        1,
        'Wolim, Maksoon or Ahryung · Land of the Morning Light',
      ),
      _route(
        'sangpyeong-rice',
        10,
        820140,
        1,
        'Wolim, Maksoon or Ahryung · Land of the Morning Light',
      ),
      _route(
        'sangpyeong-alchemy-tool',
        100,
        3750,
        1,
        'Deokpal · Dalbeol Village',
      ),
      _route('sangpyeong-herb', 10, 820143, 1, 'Deokpal · Dalbeol Village'),
      _route('sangpyeong-plywood', 10, 820893, 1, 'Yooan · Moodle Village'),
      _route(
        'sangpyeong-hongik',
        500,
        65267,
        30,
        'Dohoon · Land of the Morning Light',
        limit: const ExchangeLimit.oncePerFamily(),
        notes: const ['Also gives 100 Contribution EXP.'],
        sources: [_loml],
      ),
      _worker('Dokkebi', 64853, 'Dokkebi Princess · Dokkebi Forest'),
      _worker('Dolswe', 64861, 'Honorable Choi · Land of the Morning Light'),
      _worker('Shellfolk', 64857, 'Chulong · Land of the Morning Light'),
    ],
  ),
  _currency(
    id: 'sangpyeong-chest',
    itemId: 66783,
    activity: 'Geowan (Byeot County) · 1,000 Sangpyeong Coins per chest',
    sources: [_loml, _sangpyeongChest],
    routes: [
      _route(
        'sangpyeong-chest-harmony',
        2,
        820035,
        1,
        'Miss Myo · Byeot County',
        limit: const ExchangeLimit.oncePerFamily(),
        notes: const ['Also gives 100 Contribution EXP.'],
      ),
    ],
    notes: const ["Two chests for Miss Myo's quest (once per family)."],
  ),
  _currency(
    id: 'witchs-delicacy',
    itemId: 9780,
    activity: 'Cooking',
    sources: [_life],
    routes: [
      _route(
        'witchs-delicacy-beer',
        10,
        9213,
        500,
        'Liana · major cities; Nadia Rowen · Olvia',
      ),
      _route(
        'witchs-delicacy-milk',
        10,
        9065,
        120,
        'Liana · major cities; Nadia Rowen · Olvia',
      ),
      _experience(
        'witchs-delicacy-exp',
        10,
        'Cooking',
        'Liana · major cities; Nadia Rowen · Olvia',
      ),
    ],
  ),
  _currency(
    id: 'mysterious-catalyst',
    itemId: 9781,
    activity: 'Alchemy',
    sources: [_life],
    routes: [
      _route(
        'catalyst-reagent',
        10,
        5301,
        200,
        'Dalishain · major cities; Bofin · Olvia',
      ),
      _route(
        'catalyst-darkness',
        10,
        4801,
        200,
        'Dalishain · major cities; Bofin · Olvia',
      ),
      _route(
        'catalyst-flame',
        10,
        4802,
        200,
        'Dalishain · major cities; Bofin · Olvia',
      ),
      _route(
        'catalyst-rifts',
        10,
        4803,
        200,
        'Dalishain · major cities; Bofin · Olvia',
      ),
      _route(
        'catalyst-earth',
        10,
        4804,
        200,
        'Dalishain · major cities; Bofin · Olvia',
      ),
      _route(
        'catalyst-time',
        10,
        4805,
        200,
        'Dalishain · major cities; Bofin · Olvia',
      ),
      _route(
        'catalyst-shining',
        10,
        9733,
        5,
        'Dalishain · major cities; Bofin · Olvia',
      ),
      _experience(
        'catalyst-exp',
        10,
        'Alchemy',
        'Dalishain · major cities; Bofin · Olvia',
      ),
    ],
  ),
  _currency(
    id: 'blush-leaf',
    itemId: 9795,
    activity: 'Farming',
    sources: [_life],
    routes: [
      _route(
        'blush-pepper',
        20,
        6717,
        4,
        'Liana · major cities; Camellia Loggia · Loggia Farm',
      ),
      _route(
        'blush-fodder',
        20,
        50804,
        1,
        'Liana · major cities; Camellia Loggia · Loggia Farm',
      ),
      _experience(
        'blush-exp',
        20,
        'Farming',
        'Liana · major cities; Camellia Loggia · Loggia Farm',
      ),
    ],
  ),
  _currency(
    id: 'discarded-bottle',
    itemId: 9796,
    activity: 'Fishing',
    sources: [_life],
    routes: [
      _route(
        'bottle-chair',
        5,
        12930,
        1,
        'Liana · major cities; Crio · Velia',
        notes: const [
          'This chair expires after 7 days and cannot be repaired.',
        ],
      ),
      _route(
        'bottle-silver-key',
        5,
        44165,
        15,
        'Liana · major cities; Crio · Velia',
      ),
      _route('bottle-conch', 5, 50809, 1, 'Liana · major cities; Crio · Velia'),
      _experience(
        'bottle-exp',
        5,
        'Fishing',
        'Liana · major cities; Crio · Velia',
      ),
    ],
  ),
  _currency(
    id: 'royal-fern-root',
    itemId: 757004,
    activity: 'Training quests · Liana or Wapra',
    sources: [_courserMaterials],
    notes: const ['Each row is a separate choice.'],
    routes: [
      _route('fern-fodder', 3, 50804, 1, 'Wapra · Stonetail Horse Ranch'),
      _route('fern-conch', 3, 50809, 1, 'Wapra · Stonetail Horse Ranch'),
      _route('fern-hoof-root', 3, 50810, 1, 'Wapra · Stonetail Horse Ranch'),
    ],
  ),
  _currency(
    id: 'wildspark',
    itemId: 9799,
    activity: 'Hunting',
    sources: [_fairy],
    routes: [
      _route('wildspark-spirit', 10, 50806, 1, 'Liana · major cities'),
      _route('wildspark-gem', 10, 4999, 5, 'Liana · major cities'),
      _experience('wildspark-exp', 10, 'Hunting', 'Liana · major cities'),
    ],
  ),
  _currency(
    id: 'fairys-breath',
    itemId: 821371,
    activity: 'Gathering',
    notes: const [
      'Take Fairy’s Breath from inventory to Dalishain in a major city.',
    ],
    sources: [_fairy],
    routes: [
      _route('fairy-grass', 10, 5439, 30, 'Dalishain · major cities'),
      _route('fairy-log', 10, 4605, 20, 'Dalishain · major cities'),
      _route('fairy-stone', 10, 4006, 12, 'Dalishain · major cities'),
      _route('fairy-fruit', 10, 5205, 1, 'Dalishain · major cities'),
      _route('fairy-trace', 10, 5960, 1, 'Dalishain · major cities'),
      _experience('fairy-exp', 10, 'Gathering', 'Dalishain · major cities'),
    ],
  ),
  _currency(
    id: 'dormant-fairys-breath',
    itemId: 820014,
    activity: 'Older Gathering rewards',
    legacy: true,
    sources: [_fairy],
    notes: const [
      'No longer drops. Existing copies still have these exchanges.',
    ],
    routes: [
      _route('dormant-fairy-sharp', 10, 4998, 2, 'Dalishain · major cities'),
      _experience(
        'dormant-fairy-exp',
        10,
        'Gathering',
        'Dalishain · major cities',
      ),
    ],
  ),
  _currency(
    id: 'peridot-petal',
    itemId: 44328,
    activity: 'Kamasylvia quests',
    routes: [
      _route(
        'peridot-conch',
        10,
        50809,
        1,
        'Old Wisdom Tree or Stonetail Horse Ranch',
      ),
      _route(
        'peridot-spirit',
        10,
        50806,
        1,
        'Old Wisdom Tree or Stonetail Horse Ranch',
      ),
      _route(
        'peridot-fruit',
        10,
        50808,
        1,
        'Old Wisdom Tree or Stonetail Horse Ranch',
      ),
      _route(
        'peridot-tread',
        50,
        820022,
        1,
        'Old Wisdom Tree or Stonetail Horse Ranch',
      ),
    ],
  ),
  _currency(
    id: 'lailas-petal',
    itemId: 54031,
    activity: 'Gathering, Fishing and combat',
    routes: [
      _route(
        'laila-wings',
        2,
        54033,
        1,
        'Theiah · Kamasylve Temple',
        requirements: const [
          'Reach level 53, complete the Calpheon main quest, then complete Fairy Queen Theiah.',
        ],
        notes: const [
          'The closed wings can be sold to an NPC. Fairy tiers inside are random and are not valued.',
        ],
      ),
      _route(
        'laila-blessing',
        10,
        18474,
        1,
        'Theiah · Kamasylve Temple',
        requirements: const [
          'Reach level 53, complete the Calpheon main quest, then complete Fairy Queen Theiah.',
        ],
      ),
    ],
  ),
  _currency(
    id: 'seal-of-the-undying-20261126',
    itemId: 980202,
    activity: 'Pit of the Undying · Weekly duels',
    notes: const ['Uses seals earned from 26 Nov 2026.'],
    identitySource: const ExchangeSource(
      'New seal · Korean client',
      'https://bdocodex.com/kr/item/980202/',
    ),
    sources: [_novemberRewards],
    routes: [
      // (reward item, seal cost, quantity, exchange limit)
      for (final (item, cost, quantity, limit) in const [
        (17795, 6000, 1, 1),
        (289250, 9000, 1, 1),
        (289200, 3000, 1, 2),
        (289150, 2000, 1, 2),
        (289100, 1000, 1, 2),
        (16080, 700, 1000, 5),
        (761907, 50, 1, 10),
        (890001, 150, 1, 10),
        (761801, 10, 1, 10),
        (767984, 600, 1, 5),
      ])
        _route(
          'undying-family-$item',
          cost,
          item,
          quantity,
          'Manage Currency',
          limit: ExchangeLimit.family(limit),
          sources: [_novemberRewards],
        ),
      for (final (item, cost, quantity, limit) in const [
        (820022, 80, 10, 1),
        (1178, 80, 10, 1),
        (734, 80, 10, 1),
        (771, 80, 10, 1),
        (748, 80, 10, 1),
        (1161, 80, 10, 1),
        (1200, 80, 10, 1),
        (576, 10, 10, 5),
        (733, 10, 5, 5),
        (16080, 100, 100, 5),
        (756310, 100, 1, 5),
      ])
        _route(
          'undying-weekly-$item',
          cost,
          item,
          quantity,
          'Manage Currency',
          limit: ExchangeLimit.weekly(limit),
          sources: [_novemberRewards],
        ),
      for (final (item, cost) in const [
        (17572, 20),
        (752023, 1),
        (721062, 10),
        (45026, 3),
        (65633, 1),
        (65634, 1),
        (65632, 1),
      ])
        _route(
          'undying-repeat-$item',
          cost,
          item,
          1,
          'Manage Currency',
          sources: [_novemberRewards],
        ),
    ],
  ),
  _currency(
    id: 'morning-light-boss-token',
    itemId: 761952,
    activity:
        'Land of the Morning Light world bosses · Hwanghae party boss hauls',
    sources: [_boss, _bossCrystalLimit, _novemberRewards],
    routes: [
      _route(
        'morning-token-family-embers',
        2,
        767079,
        50,
        'Manage Currency',
        limit: const ExchangeLimit.unconfirmed(),
        sources: [_itemSource(761952)],
      ),
      _route(
        'morning-token-gold',
        1,
        4,
        1,
        'Manage Currency',
        sources: [_boss],
      ),
      _route(
        'morning-token-ember',
        1,
        767079,
        1,
        'Manage Currency',
        limit: const ExchangeLimit.weekly(4),
        sources: [_boss],
      ),
      _route(
        'morning-token-crystal',
        1,
        820935,
        8,
        'Manage Currency',
        limit: const ExchangeLimit.weekly(8),
        sources: [_boss, _bossCrystalLimit],
      ),
    ],
  ),
  _currency(
    id: 'hunters-seal',
    itemId: 44186,
    activity: 'Bosses and combat rewards',
    routes: [..._hunterSealRoutes()],
  ),
  _currency(
    id: 'atanis-element',
    itemId: 752530,
    activity: 'Combat in selected monster zones',
    routes: [
      _route('atanis-fruit', 1, 5205, 15, 'Manage Currency'),
      _route('atanis-gold', 1, 3, 1, 'Manage Currency'),
      _route('atanis-origin', 20, 50801, 1, 'Manage Currency'),
      for (final id in const [40752, 40754, 40756, 40758, 40760, 40762])
        _route('atanis-$id', 1, id, 1, 'Manage Currency'),
    ],
  ),
  _currency(
    id: 'dark-spirits-greed',
    itemId: 767887,
    activity: 'Dark Rifts',
    sources: [_greed, _greedLimits],
    notes: const [
      'Uses the current Manage Currency item, not the older same-named item.',
    ],
    routes: [
      _route('greed-advice-50', 50, 17849, 1, 'Manage Currency'),
      for (final id in const [15616, 15712, 15714])
        _route('greed-crystal-$id', 30, id, 1, 'Manage Currency'),
      _route('greed-claw', 15, 40258, 1, 'Manage Currency', sources: [_greed]),
      _route('greed-gold-100', 5, 4, 1, 'Manage Currency'),
      _route('greed-aura', 2, 42435, 1, 'Manage Currency'),
      _route('greed-mass', 1, 752023, 10, 'Manage Currency'),
      _route('greed-gold-10', 1, 3, 2, 'Manage Currency'),
      for (final entry in const [
        (20, 50801, 1, 2),
        (5, 17572, 1, 3),
        (3, 45162, 2, 5),
        (2, 54031, 10, 2),
        (15, 734, 1, 2),
        (10, 3743, 1, 2),
        (10, 3744, 1, 2),
      ])
        _route(
          'greed-weekly-${entry.$2}',
          entry.$1,
          entry.$2,
          entry.$3,
          'Manage Currency',
          limit: ExchangeLimit.weekly(entry.$4),
          sources: [_greedLimits],
        ),
      for (final entry in const [
        (50, 15626, 1),
        (50, 15627, 1),
        (50, 15654, 1),
        (30, 17899, 1),
        (10, 721044, 3),
      ])
        _route(
          'greed-family-${entry.$2}',
          entry.$1,
          entry.$2,
          1,
          'Manage Currency',
          limit: ExchangeLimit.family(entry.$3),
          sources: [_greedLimits],
        ),
      _route(
        'greed-family-desperate',
        5,
        761801,
        1,
        'Manage Currency',
        limit: const ExchangeLimit.family(10),
        sources: [
          _greedDesperate,
          const ExchangeSource(
            'Official Desperate Crystal reward and NPC value',
            'https://blackdesert.pearlabyss.com/Asia/en-US/News/Notice/Detail?_boardNo=8017',
          ),
        ],
      ),
    ],
  ),
  _currency(
    id: 'sea-monster-fang',
    itemId: 756056,
    activity: 'Sea monsters',
    notes: const [
      'Rovinia · Velia',
      'Ruvinia · Port Epheria',
      'Revinia · Iliya Island',
      'Rebinia · Lema Island',
      'Livenia · Oquilla’s Eye',
      'Ravinia · Crow’s Nest',
    ],
    routes: [
      _route(
        'fang-ocean-oil',
        1,
        9727,
        1,
        'Crow Coin Exchange or Trade Goods Exchange NPC',
      ),
      _route(
        'fang-whale-tendon',
        1,
        9729,
        1,
        'Crow Coin Exchange or Trade Goods Exchange NPC',
      ),
    ],
  ),
  _currency(
    id: 'crow-coin',
    itemId: 10,
    activity: 'Bartering and sea activities',
    sources: [_crow],
    notes: const [
      'Current weekly reward boxes at Rebinia. Each box has its own allowance.',
      'The old daily Manos boxes were removed in May 2026.',
      'Other Crow Coin shop materials are not included in this list.',
    ],
    routes: [
      for (final entry in const [
        (200, 752066, 721003),
        (200, 752068, 44195),
        (200, 752067, 16080),
        (150, 890054, 756001),
      ])
        _route(
          'crow-box-${entry.$2}',
          entry.$1,
          entry.$3,
          20,
          'Rebinia · Lema Island',
          containerItemId: entry.$2,
          limit: const ExchangeLimit.weekly(10),
          notes: [
            'Open the box to receive 20 ${exchangeItems[entry.$3]!.name}.',
          ],
          sources: [_crow, _itemSource(entry.$2)],
        ),
      _route(
        'crow-blue-sea-box',
        5000,
        890055,
        1,
        'Rebinia · Lema Island',
        limit: const ExchangeLimit.weekly(3),
        notes: const [
          'The crystal inside is random. Its resale value is not estimated.',
        ],
        sources: [_crow, _itemSource(890055)],
      ),
    ],
  ),
  _currency(
    id: 'divine-coin',
    itemId: 980170,
    activity: 'Exchange Inner Edania monster loot with Lafi Bedmountain',
    sources: [_divine],
    notes: const [
      'Take one of these to Lafi Bedmountain, Storage Keeper at Angavu Outpost, for 1 Divine Coin:',
      '85 Branch of Abundance',
      '80 Black Crystal Fragment',
      "70 Elion Follower's Helmet",
      '65 Scorched Belt Ornament',
      "65 Elion Follower's Mark",
      '60 Broken Gloves of the Void',
      'The coin goes to Manage Currency. Each reward below is a separate choice.',
    ],
    routes: [
      _route(
        'divine-gluttony',
        10,
        821344,
        1,
        'Manage Currency',
        sources: [_divine],
      ),
      _route(
        'divine-sycraia',
        10,
        821347,
        1,
        'Manage Currency',
        sources: [_divine],
      ),
      _route(
        'divine-void',
        10,
        821182,
        1,
        'Manage Currency',
        sources: [_divine],
      ),
      _route(
        'divine-gold',
        1,
        4,
        1,
        'Manage Currency',
        sources: [_divine],
        notes: const [
          'Exchange the Gold Bar with a Storage Keeper for 10,000,000 silver.',
        ],
      ),
    ],
  ),
  // Five selected currencies; all current rewards are included at user request.
  _currency(
    id: 'mornings-gratitude-token',
    itemId: 761321,
    activity: 'Royal Workshops · Land of the Morning Light',
    sources: [_royalWorkshop],
    notes: const [
      'Each 30,000 tokens buys one chosen item, not all five.',
      'Keep any tokens you still need for workshop unlocks.',
    ],
    routes: [
      for (final id in const [821143, 821141, 821145, 821137, 821139])
        _route(
          'gratitude-$id',
          30000,
          id,
          1,
          'Heo Seungwon · Yukjo Street',
          sources: [_itemSource(761321), _royalWorkshop],
        ),
    ],
  ),
  _currency(
    id: 'seal-of-solare',
    itemId: 65396,
    activity: 'Arena of Solare',
    sources: [_solare],
    routes: [
      for (final id in const [734, 748, 771])
        _route('solare-$id', 15, id, 1, 'Manage Currency', sources: [_solare]),
      _route('solare-732', 2, 732, 1, 'Manage Currency', sources: [_solare]),
      _route(
        'solare-potion-box',
        1,
        575,
        3,
        'Manage Currency',
        containerItemId: 65401,
        notes: const ['Open the box for three Whale Tendon Potions.'],
        sources: [_solare, _itemSource(65401)],
      ),
      for (final entry in const [
        (35, 1178, 3, 3),
        (20, 733, 5, 2),
        (20, 576, 25, 1),
      ])
        _route(
          'solare-weekly-${entry.$2}',
          entry.$1,
          entry.$2,
          entry.$3,
          'Manage Currency',
          limit: ExchangeLimit.weekly(entry.$4),
          sources: [_solare],
        ),
      for (final id in const [320009, 320011, 320010])
        _route(
          'solare-family-$id',
          5000,
          id,
          1,
          'Manage Currency',
          limit: const ExchangeLimit.oncePerFamily(),
          sources: [_solare],
        ),
      for (final entry in const [
        (150, 890001, 1, 3),
        (30, 820022, 3, 5),
        (30, 45912, 1, 3),
        (30, 761018, 10, 5),
        (20, 17572, 3, 3),
        (20, 45162, 30, 3),
        (20, 768160, 10, 10),
        (5, 59858, 1, 10),
        (5, 59859, 1, 10),
        (5, 59860, 1, 10),
      ])
        _route(
          'solare-weekly-${entry.$2}',
          entry.$1,
          entry.$2,
          entry.$3,
          'Manage Currency',
          limit: ExchangeLimit.weekly(entry.$4),
          sources: [_solare],
        ),
      for (final id in const [45107, 45105])
        _route(
          'solare-daily-$id',
          20,
          id,
          1,
          'Manage Currency',
          limit: const ExchangeLimit.daily(1),
          sources: [_solare],
        ),
      for (final entry in const [(10, 4), (5, 45026), (1, 3)])
        _route(
          'solare-${entry.$2}',
          entry.$1,
          entry.$2,
          1,
          'Manage Currency',
          sources: [_solare],
        ),
    ],
  ),
  _currency(
    id: 'energy-of-lakiaro',
    itemId: 42497,
    activity: 'Lakiaro gathering',
    sources: [_lakiaro],
    routes: [
      _route(
        'lakiaro-swiftness',
        1,
        735,
        1,
        'Manage Currency',
        sources: [_lakiaro],
      ),
      for (final entry in const [(500, 820152), (100, 11017)])
        _route(
          'lakiaro-family-${entry.$2}',
          entry.$1,
          entry.$2,
          1,
          'Manage Currency',
          limit: const ExchangeLimit.oncePerFamily(),
          sources: [_lakiaro],
        ),
      for (final entry in const [
        (60, 752825, 1),
        (30, 757004, 50),
        (5, 757010, 1),
      ])
        _route(
          'lakiaro-weekly-${entry.$2}',
          entry.$1,
          entry.$2,
          entry.$3,
          'Manage Currency',
          limit: const ExchangeLimit.weekly(1),
          sources: [_lakiaro],
        ),
      for (final entry in const [
        (10, 59861),
        (4, 4917),
        (2, 50815),
        (2, 50816),
        (2, 50817),
        (1, 44195),
      ])
        _route(
          'lakiaro-${entry.$2}',
          entry.$1,
          entry.$2,
          1,
          'Manage Currency',
          sources: [_lakiaro],
        ),
      _route(
        'lakiaro-tea',
        10,
        750490,
        1,
        'Manage Currency',
        limit: const ExchangeLimit.weekly(5),
        sources: [_lakiaro],
      ),
    ],
  ),
  _currency(
    id: 'medal-of-glory',
    itemId: 767325,
    activity: 'Node War · Conquest War · War of the Roses',
    sources: [_glory],
    routes: [
      for (final id in const [734, 771])
        _route('glory-$id', 1, id, 1, 'Manage Currency', sources: [_glory]),
      for (final entry in const [(10, 1178, 10), (3, 576, 30), (2, 733, 10)])
        _route(
          'glory-weekly-${entry.$2}',
          entry.$1,
          entry.$2,
          entry.$3,
          'Manage Currency',
          limit: const ExchangeLimit.weekly(1),
          sources: [_glory],
        ),
      for (final entry in const [
        (500, 607185),
        (250, 289250),
        (150, 289200),
        (85, 289150),
        (50, 289100),
        (10, 1000509),
        (10, 1000510),
        (10, 1000511),
        (10, 1000512),
        (10, 1000513),
      ])
        _route(
          'glory-family-${entry.$2}',
          entry.$1,
          entry.$2,
          1,
          'Manage Currency',
          limit: const ExchangeLimit.oncePerFamily(),
          sources: [_glory],
        ),
      for (final entry in const [
        (30, 16080, 500, 2),
        (10, 45026, 50, 1),
        (10, 820022, 10, 1),
        (5, 17572, 5, 1),
      ])
        _route(
          'glory-weekly-${entry.$2}',
          entry.$1,
          entry.$2,
          entry.$3,
          'Manage Currency',
          limit: ExchangeLimit.weekly(entry.$4),
          sources: [_glory],
        ),
      _route('glory-45124', 10, 45124, 1, 'Manage Currency', sources: [_glory]),
    ],
  ),
  _currency(
    id: 'battlefield-token',
    itemId: 890002,
    activity: 'Red Battlefield',
    sources: [_battlefield],
    routes: [
      for (final entry in const [
        (3, 734, 1, 10),
        (3, 771, 1, 10),
        (1, 576, 5, 5),
        (1, 733, 2, 5),
      ])
        _route(
          'battlefield-weekly-${entry.$2}',
          entry.$1,
          entry.$2,
          entry.$3,
          'Manage Currency',
          limit: ExchangeLimit.weekly(entry.$4),
          sources: [_battlefield],
        ),
      for (final entry in const [
        (50, 890003, 1, 3),
        (3, 721003, 30, 7),
        (3, 820022, 1, 10),
        (3, 768160, 10, 10),
        (2, 45026, 5, 10),
        (1, 8042, 5, 1),
        (1, 59858, 1, 10),
        (1, 59859, 1, 10),
        (1, 59860, 1, 10),
      ])
        _route(
          'battlefield-weekly-${entry.$2}',
          entry.$1,
          entry.$2,
          entry.$3,
          'Manage Currency',
          limit: ExchangeLimit.weekly(entry.$4),
          sources: [_battlefield],
        ),
      for (final entry in const [(50, 4989), (1, 4)])
        _route(
          'battlefield-${entry.$2}',
          entry.$1,
          entry.$2,
          1,
          'Manage Currency',
          sources: [_battlefield],
        ),
    ],
  ),
  ..._walletCurrencies(),
]);

List<ExchangeCurrency> exchangeCatalogAt(DateTime time) => List.unmodifiable(
  _allExchangeCurrencies.where(
    (c) => c.availableBefore == null || time.isBefore(c.availableBefore!),
  ),
);

List<ExchangeCurrency> get exchangeCatalog {
  final now = DateTime.now().toUtc();
  final day = DateTime.utc(now.year, now.month, now.day);
  if (_catalogDay != day) {
    _catalogDay = day;
    _todayCatalog = exchangeCatalogAt(day);
  }
  return _todayCatalog;
}

DateTime? _catalogDay;
List<ExchangeCurrency> _todayCatalog = const [];

// Physical items that can be taken from inventory to an exchange NPC.
const exchangeInventoryIds = {
  66771,
  66783,
  821371,
  820014,
  9780,
  9781,
  9795,
  9796,
  9799,
  757004,
  44328,
  54031,
  756056,
  761321,
};

String _exchangeSearchText(String value) =>
    value.toLowerCase().replaceAll(RegExp("['’]"), '');

typedef ExchangeRewardOffer = ({ExchangeRoute route, ExchangeReward reward});

List<ExchangeRewardOffer> findExchangeRewardOffers(
  ExchangeCurrency currency,
  String query,
) {
  final text = _exchangeSearchText(query).trim();
  if (text.isEmpty) return const [];
  final terms = text.split(RegExp(r'\s+'));
  bool matches(ExchangeReward reward) =>
      terms.every(_exchangeSearchText(reward.name).contains);
  return [
    for (final route in currency.routes)
      for (final reward in [
        ...route.rewards,
        if (route.rewardContainer != null)
          ExchangeReward.item(route.rewardContainer),
      ])
        if (matches(reward)) (route: route, reward: reward),
  ];
}

List<ExchangeCurrency> findExchangeCurrencies(
  String query, {
  required int Function(ExchangeCurrency) owned,
}) {
  final terms = _exchangeSearchText(
    query,
  ).trim().split(RegExp(r'\s+')).where((term) => term.isNotEmpty);
  int rank(ExchangeCurrency c) {
    final name = _exchangeSearchText(c.item.name);
    if (terms.every(name.contains)) return 0;
    if (findExchangeRewardOffers(c, query).isNotEmpty) return 1;
    final text = [
      name,
      c.sourceActivity,
      ...c.routes.expand(
        (r) => [
          r.location,
          if (r.rewardContainer != null) r.rewardContainer!.name,
          ...r.rewards.map((v) => v.name),
        ],
      ),
    ].join(' ').toLowerCase();
    return terms.every(_exchangeSearchText(text).contains) ? 2 : 3;
  }

  final matches = [
    for (final c in exchangeCatalog)
      (currency: c, rank: rank(c), held: owned(c) > 0),
  ]..removeWhere((entry) => entry.rank == 3);
  matches.sort((a, b) {
    if (a.rank != b.rank) return a.rank.compareTo(b.rank);
    if (a.held != b.held) return a.held ? -1 : 1;
    return a.currency.item.name.compareTo(b.currency.item.name);
  });
  return [for (final entry in matches) entry.currency];
}
