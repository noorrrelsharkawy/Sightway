class Detection {
  final String label, side;
  final double score;
  const Detection(this.label, this.side, this.score);
  String get title => '$label $side';

  static const labels = [
    'Person',
    'Bicycle',
    'Car',
    'Motorcycle',
    'Airplane',
    'Bus',
    'Train',
    'Truck',
    'Boat',
    'Traffic light',
    'Fire hydrant',
    'Stop sign',
    'Parking meter',
    'Bench',
    'Bird',
    'Cat',
    'Dog',
    'Horse',
    'Sheep',
    'Cow',
    'Elephant',
    'Bear',
    'Zebra',
    'Giraffe',
    'Backpack',
    'Umbrella',
    'Handbag',
    'Tie',
    'Suitcase',
    'Frisbee',
    'Skis',
    'Snowboard',
    'Sports ball',
    'Kite',
    'Baseball bat',
    'Baseball glove',
    'Skateboard',
    'Surfboard',
    'Tennis racket',
    'Bottle',
    'Wine glass',
    'Cup',
    'Fork',
    'Knife',
    'Spoon',
    'Bowl',
    'Banana',
    'Apple',
    'Sandwich',
    'Orange',
    'Broccoli',
    'Carrot',
    'Hot dog',
    'Pizza',
    'Donut',
    'Cake',
    'Chair',
    'Couch',
    'Potted plant',
    'Bed',
    'Dining table',
    'Toilet',
    'Tv',
    'Laptop',
    'Mouse',
    'Remote',
    'Keyboard',
    'Cell phone',
    'Microwave',
    'Oven',
    'Toaster',
    'Sink',
    'Refrigerator',
    'Book',
    'Clock',
    'Vase',
    'Scissors',
    'Teddy bear',
    'Hair drier',
    'Toothbrush',
  ];

  static List<Detection> decode(List<double> output) {
    if (output.length != 1800) {
      throw const FormatException('Unexpected model output');
    }
    final detections = <Detection>[];
    for (int i = 0; i < output.length; i += 6) {
      final score = output[i + 4], id = output[i + 5];
      if (!score.isFinite ||
          score < .45 ||
          score > 1 ||
          !id.isFinite ||
          id < 0 ||
          id >= labels.length ||
          id != id.truncate()) {
        continue;
      }
      final box = output.sublist(i, i + 4);
      if (!box.every((v) => v.isFinite)) continue;
      final p = box.map((v) => v.clamp(0.0, 1.0)).toList();
      if (p[0] >= p[2] || p[1] >= p[3]) continue;
      final center = (p[0] + p[2]) / 2;
      detections.add(
        Detection(
          labels[id.toInt()],
          center < .33
              ? 'on the left'
              : center > .67
              ? 'on the right'
              : 'in the center',
          score,
        ),
      );
    }
    detections.sort((a, b) => b.score.compareTo(a.score));
    return detections;
  }
}
