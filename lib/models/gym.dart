/// The order is the one shown on the Gym screen.
enum Muscle {
  chest('Chest'),
  back('Back'),
  shoulders('Shoulders'),
  biceps('Biceps'),
  triceps('Triceps'),
  legs('Legs'),
  core('Core');

  const Muscle(this.label);
  final String label;
}

/// What one exercise trains. The order is the workout's until the user has
/// shown their own: heavy first. Names are saved, so never rename one.
enum MusclePart {
  quads(Muscle.legs, 'Quads'),
  hamstrings(Muscle.legs, 'Hamstrings'),
  quadsAlone(Muscle.legs, 'Leg extension'),
  upperChest(Muscle.chest, 'Upper chest'),
  middleChest(Muscle.chest, 'Middle and lower chest'),
  lats(Muscle.back, 'Lats'),
  middleBack(Muscle.back, 'Middle back'),
  frontShoulder(Muscle.shoulders, 'Front shoulder'),
  sideShoulder(Muscle.shoulders, 'Side shoulder'),
  rearShoulder(Muscle.shoulders, 'Rear shoulder'),
  tricepsLong(Muscle.triceps, 'Triceps, long head'),
  tricepsSide(Muscle.triceps, 'Triceps, side head'),
  bicepsLong(Muscle.biceps, 'Biceps, long head'),
  bicepsShort(Muscle.biceps, 'Biceps, short head'),
  brachialis(Muscle.biceps, 'Biceps, underneath'),
  calves(Muscle.legs, 'Calves'),
  core(Muscle.core, 'Core');

  const MusclePart(this.muscle, this.label);
  final Muscle muscle;
  final String label;

  static List<MusclePart> of(Iterable<Muscle> muscles) =>
      [for (final p in values) if (muscles.contains(p.muscle)) p];
}

class Exercise {
  const Exercise(this.id, this.name, this.part);

  /// Saved with every entry, so never change one.
  final String id;
  final String name;
  final MusclePart part;

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'part': part.name};

  factory Exercise.fromJson(Map<String, dynamic> j) => Exercise(
      j['id'] as String,
      j['name'] as String,
      MusclePart.values.byName(j['part'] as String));
}

/// The first of each part is what a new user gets.
const commonExercises = [
  Exercise('squat', 'Squat', MusclePart.quads),
  Exercise('leg_press', 'Leg press', MusclePart.quads),
  Exercise('hack_squat', 'Hack squat', MusclePart.quads),
  Exercise('split_squat', 'Bulgarian split squat', MusclePart.quads),
  Exercise('lunge', 'Lunges', MusclePart.quads),
  Exercise('leg_curl', 'Leg curl', MusclePart.hamstrings),
  Exercise('romanian_deadlift', 'Romanian deadlift', MusclePart.hamstrings),
  Exercise('deadlift', 'Deadlift', MusclePart.hamstrings),
  Exercise('hip_thrust', 'Hip thrust', MusclePart.hamstrings),
  Exercise('leg_extension', 'Leg extension', MusclePart.quadsAlone),
  Exercise('incline_db_press', 'Incline dumbbell press', MusclePart.upperChest),
  Exercise('incline_press', 'Incline bench press', MusclePart.upperChest),
  Exercise('low_high_fly', 'Low-to-high cable fly', MusclePart.upperChest),
  Exercise('bench_press', 'Bench press', MusclePart.middleChest),
  Exercise('db_press', 'Dumbbell press', MusclePart.middleChest),
  Exercise('chest_press', 'Chest press machine', MusclePart.middleChest),
  Exercise('dips', 'Dips', MusclePart.middleChest),
  Exercise('chest_fly', 'Chest fly', MusclePart.middleChest),
  Exercise('lat_pulldown', 'Lat pulldown', MusclePart.lats),
  Exercise('pull_up', 'Pull-ups', MusclePart.lats),
  Exercise('chin_up', 'Chin-ups', MusclePart.lats),
  Exercise('straight_arm_pulldown', 'Straight-arm pulldown', MusclePart.lats),
  Exercise('cable_row', 'Seated cable row', MusclePart.middleBack),
  Exercise('barbell_row', 'Barbell row', MusclePart.middleBack),
  Exercise('db_row', 'Dumbbell row', MusclePart.middleBack),
  Exercise('tbar_row', 'T-bar row', MusclePart.middleBack),
  Exercise('overhead_press', 'Overhead press', MusclePart.frontShoulder),
  Exercise('db_shoulder_press', 'Dumbbell shoulder press', MusclePart.frontShoulder),
  Exercise('front_raise', 'Front raise', MusclePart.frontShoulder),
  Exercise('lateral_raise', 'Lateral raise', MusclePart.sideShoulder),
  Exercise('cable_lateral_raise', 'Cable lateral raise', MusclePart.sideShoulder),
  Exercise('upright_row', 'Upright row', MusclePart.sideShoulder),
  Exercise('reverse_fly', 'Reverse fly', MusclePart.rearShoulder),
  Exercise('face_pull', 'Face pull', MusclePart.rearShoulder),
  Exercise('overhead_extension', 'Overhead triceps extension', MusclePart.tricepsLong),
  Exercise('skull_crusher', 'Skull crushers', MusclePart.tricepsLong),
  Exercise('rope_pushdown', 'Rope pushdown', MusclePart.tricepsSide),
  Exercise('bar_pushdown', 'Bar pushdown', MusclePart.tricepsSide),
  Exercise('close_grip_bench', 'Close-grip bench press', MusclePart.tricepsSide),
  Exercise('incline_curl', 'Incline dumbbell curl', MusclePart.bicepsLong),
  Exercise('barbell_curl', 'Barbell curl', MusclePart.bicepsLong),
  Exercise('preacher_curl', 'Preacher curl', MusclePart.bicepsShort),
  Exercise('concentration_curl', 'Concentration curl', MusclePart.bicepsShort),
  Exercise('cable_curl', 'Cable curl', MusclePart.bicepsShort),
  Exercise('hammer_curl', 'Hammer curl', MusclePart.brachialis),
  Exercise('reverse_curl', 'Reverse curl', MusclePart.brachialis),
  Exercise('standing_calf_raise', 'Standing calf raise', MusclePart.calves),
  Exercise('seated_calf_raise', 'Seated calf raise', MusclePart.calves),
  Exercise('cable_crunch', 'Cable crunch', MusclePart.core),
  Exercise('leg_raise', 'Hanging leg raise', MusclePart.core),
  Exercise('crunch', 'Crunches', MusclePart.core),
];

/// The best set of one exercise on one day.
class GymEntry {
  const GymEntry(
      {required this.exerciseId,
      required this.day,
      this.weight,
      required this.reps,
      required this.at});

  final String exerciseId;

  /// 'yyyy-MM-dd'
  final String day;

  /// Kilograms; null when only the reps count.
  final double? weight;
  final int reps;

  /// When it was first saved (ms), which gives the order within a workout.
  final int at;

  // A list, because there are thousands of these and a backup has a size limit.
  List<Object?> toJson() => [exerciseId, day, weight, reps, at];

  factory GymEntry.fromJson(List<dynamic> j) => GymEntry(
      exerciseId: j[0] as String,
      day: j[1] as String,
      weight: (j[2] as num?)?.toDouble(),
      reps: j[3] as int,
      at: j[4] as int);
}

/// What to train: [extra] parts come on top of the whole [muscles].
class GymChoice {
  const GymChoice(this.name, this.muscles, [this.extra = const {}]);

  final String name;
  final Set<Muscle> muscles;
  final Set<MusclePart> extra;

  List<MusclePart> get parts => [
        for (final p in MusclePart.values)
          if (muscles.contains(p.muscle) || extra.contains(p)) p,
      ];
}

const gymChoices = [
  GymChoice('Push', {Muscle.chest, Muscle.shoulders, Muscle.triceps}),
  GymChoice('Pull', {Muscle.back, Muscle.biceps}, {MusclePart.rearShoulder}),
  GymChoice('Legs', {Muscle.legs}),
  GymChoice('Upper body', {
    Muscle.chest, Muscle.back, Muscle.shoulders, Muscle.biceps, Muscle.triceps,
  }),
  GymChoice('Full body', {
    Muscle.chest, Muscle.back, Muscle.shoulders, Muscle.biceps, Muscle.triceps,
    Muscle.legs,
  }),
  GymChoice('Chest + triceps', {Muscle.chest, Muscle.triceps}),
  GymChoice('Back + biceps', {Muscle.back, Muscle.biceps}),
  GymChoice('Chest + shoulders', {Muscle.chest, Muscle.shoulders}),
];

/// One day's list.
class Workout {
  Workout(
      {required this.day,
      required this.muscles,
      this.name,
      required this.items,
      required this.suggested});

  final String day;

  /// The ready-made choice, or null for the user's own combination.
  final String? name;
  final Set<Muscle> muscles;

  /// Exercise ids, in the order shown.
  final List<String> items;

  /// Every id the app put on the list, also the ones swapped away since.
  final Set<String> suggested;

  Map<String, dynamic> toJson() => {
        'day': day,
        'name': name,
        'muscles': [for (final m in muscles) m.name],
        'items': items,
        'suggested': suggested.toList(),
      };

  factory Workout.fromJson(Map<String, dynamic> j) => Workout(
        day: j['day'] as String,
        name: j['name'] as String?,
        muscles: {
          for (final m in j['muscles'] as List) Muscle.values.byName(m as String),
        },
        items: [...(j['items'] as List).cast<String>()],
        suggested: {...(j['suggested'] as List).cast<String>()},
      );
}
