class MyRating < ApplicationRecord
  self.table_name = "my_ratings"
  self.primary_key = "tconst"

  validates :tconst, presence: true, uniqueness: true
  validates :rating, presence: true, numericality: { only_integer: true, in: 1..10 }

  belongs_to :title_basic, foreign_key: :tconst, primary_key: :tconst, optional: true

  scope :highly_rated, -> { where("rating >= ?", 8) }
  scope :low_rated, -> { where("rating <= ?", 4) }

  # Sets the rating, or removes it when blank
  def self.rate!(tconst, rating)
    return where(tconst: tconst).delete_all if rating.blank?

    record = find_or_initialize_by(tconst: tconst)
    record.rating = rating
    record.save!
  end

  def imdb_url
    "https://www.imdb.com/title/#{tconst}"
  end
end
