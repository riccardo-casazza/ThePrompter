module FavoritesHelper
  ROLE_LABELS = { "actor" => "Actor / actress", "director" => "Director", "writer" => "Writer", "composer" => "Composer" }.freeze

  def role_label(role)
    ROLE_LABELS.fetch(role, role)
  end

  def role_options(selected)
    options_for_select(ROLE_LABELS.map { |role, label| [label, role] }, selected)
  end
end
