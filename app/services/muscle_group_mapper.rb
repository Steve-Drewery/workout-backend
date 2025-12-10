class MuscleGroupMapper
  # Map exercise names to muscle groups
  MUSCLE_GROUP_MAPPINGS = {
    'chest' => [
      'bench press', 'bench', 'chest press', 'incline bench', 'decline bench',
      'dumbbell press', 'push up', 'push-up', 'chest fly', 'pec deck'
    ],
    'back' => [
      'deadlift', 'row', 'pull', 'lat pulldown', 'pull-up', 'pullup',
      'barbell row', 'dumbbell row', 'cable row', 't-bar row', 'bent over row',
      'lat raise', 'rear delt', 'face pull'
    ],
    'shoulders' => [
      'shoulder press', 'overhead press', 'ohp', 'military press', 'arnold press',
      'lateral raise', 'front raise', 'rear delt', 'face pull', 'upright row',
      'shrug', 'delt'
    ],
    'legs' => [
      'squat', 'leg press', 'leg extension', 'leg curl', 'lunges', 'lunge',
      'bulgarian split squat', 'romanian deadlift', 'rdl', 'hip thrust',
      'glute', 'calf raise', 'legs'
    ],
    'arms' => [
      'bicep', 'tricep', 'curl', 'extension', 'dip', 'hammer curl',
      'preacher curl', 'cable curl', 'tricep pushdown', 'overhead extension',
      'close grip', 'skull crusher'
    ],
    'core' => [
      'ab', 'crunch', 'plank', 'sit-up', 'leg raise', 'russian twist',
      'mountain climber', 'dead bug', 'hollow hold', 'core'
    ]
  }.freeze

  def self.muscle_group_for(exercise_name)
    return nil if exercise_name.blank?
    
    name_lower = exercise_name.downcase
    
    MUSCLE_GROUP_MAPPINGS.each do |group, keywords|
      if keywords.any? { |keyword| name_lower.include?(keyword) }
        return group
      end
    end
    
    # Default to 'other' if no match
    'other'
  end

  def self.all_groups
    MUSCLE_GROUP_MAPPINGS.keys + ['other']
  end
end

