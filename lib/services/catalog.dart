/// Shared lists used by the setup wizard, bin shop and job screens.
class BinPreset {
  const BinPreset(this.name, this.litres, this.image, this.suggestedPrice);
  final String name;
  final int litres; // 0 = bag
  final String image;
  final double suggestedPrice;

  String get size => litres == 0 ? 'Bag' : '${litres}L';
}

const kBinPresets = <BinPreset>[
  BinPreset('Borla Bag', 0, 'assets/images/plasticbag.png', 5),
  BinPreset('Kitchen bin - 50L', 50, 'assets/images/bin.png', 60),
  BinPreset('Borla Standard - 100L', 100, 'assets/images/100l.png', 180),
  BinPreset('Borla Standard - 140L', 140, 'assets/images/140.png', 250),
  BinPreset('Borla Large - 240L', 240, 'assets/images/240L.png', 380),
  BinPreset('Borla Plus - 360L', 360, 'assets/images/360l.png', 520),
  BinPreset('Borla Extra - 660L', 660, 'assets/images/660l.png', 1400),
  BinPreset('Skip - 1100L', 1100, 'assets/images/660l.png', 2600),
];

const kVehicleTypes = <(String, String)>[
  ('tricycle', 'Tricycle (aboboyaa)'),
  ('truck', 'Compactor / truck'),
  ('pickup', 'Pickup / van'),
  ('motorbike', 'Motorbike + box'),
  ('cart', 'Hand cart'),
];

String vehicleLabel(String id) =>
    kVehicleTypes.firstWhere((v) => v.$1 == id, orElse: () => (id, id)).$2;

const kMaterials = ['Plastic', 'Paper', 'Glass', 'Organic', 'Metal', 'E-waste'];

const kPartnerships = ['Supply vehicles', 'Supply drivers', 'Invest / partner', 'Bulk contracts'];
