class TitleAward < ApplicationRecord
  self.table_name = "title_awards"
  self.primary_key = "tconst"

  belongs_to :title_basic, foreign_key: :tconst, primary_key: :tconst, optional: true

  AWARD_LABELS = {
    oscar_best_picture: "Oscar",
    golden_globe_drama: "GG Drama",
    golden_globe_musical_comedy: "GG Comedy",
    golden_globe_foreign: "GG Foreign",
    golden_globe_animated: "GG Animated",
    tiff_peoples_choice: "TIFF",
    cannes_palme_dor: "Palme d'Or",
    cannes_un_certain_regard: "Un Certain Regard",
    venice_golden_lion: "Golden Lion",
    venice_grand_jury: "Venice Grand Jury"
  }.freeze

  AWARD_COLUMNS = AWARD_LABELS.keys.freeze

  scope :with_any_award, -> {
    where(AWARD_COLUMNS.map { |col| "#{col} = true" }.join(" OR "))
  }

  def awards_list
    AWARD_COLUMNS.select { |col| send(col) }
  end

  def award_labels
    AWARD_LABELS.values_at(*awards_list)
  end

  def has_any_award?
    AWARD_COLUMNS.any? { |col| send(col) }
  end
end
