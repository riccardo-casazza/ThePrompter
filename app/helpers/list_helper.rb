module ListHelper
  # Header link sorting a list by a column, keeping the given filters.
  # The first click sorts in ascending order, the next one reverses it.
  def list_sort_link(label, column, default:, filters:)
    active = (params[:sort].presence || default) == column
    descending = active && params[:sort_direction] == "desc"
    indicator = active ? tag.span(descending ? "▼" : "▲", class: "sort-indicator") : ""
    kept = params.permit(*filters).to_h.symbolize_keys.compact_blank

    link_to url_for(kept.merge(sort: column, sort_direction: active && !descending ? "desc" : "asc", only_path: true)) do
      safe_join([label, " ", indicator])
    end
  end

  # Button hiding a title, or showing it again. Its row fades once changed, so that a mistake can be undone.
  def hide_button(tconst, hidden: false)
    tag.button(hidden ? "Unhide" : "Hide", type: "button", class: "hide-button",
               data: { url: blacklisted_title_path(tconst), hidden: hidden })
  end

  # No / Yes / Only switch
  def tri_state_filter(name, label, value)
    choices = %w[no yes only].map do |choice|
      id = "#{name}_#{choice}"
      radio_button_tag(name, choice, value == choice, id: id) + label_tag(id, choice.capitalize)
    end
    tag.span(label, id: "#{name}_label", class: "switch-label") +
      tag.span(safe_join(choices), class: "switch", role: "radiogroup", "aria-labelledby": "#{name}_label")
  end

  def imdb_score(title)
    return if title.average_rating.blank?

    level = if title.average_rating >= 7.5 then "high" elsif title.average_rating >= 6 then "medium" else "low" end
    votes = number_to_human(title.num_votes, format: "%n%u", precision: 3, units: { unit: "", thousand: "K", million: "M" })
    tag.span(title.average_rating, class: "score #{level}") + " " +
      tag.span(votes, class: "votes", title: "#{number_with_delimiter(title.num_votes)} votes")
  end

  def short_date(date)
    tag.time(date.strftime("%-d %b %Y"), datetime: date.iso8601, class: "date") if date
  end

  # "Comedy, Drama · 1h 56m"
  def title_facts(title)
    minutes = title.runtime_minutes
    runtime = minutes >= 60 ? "#{minutes / 60}h\u00A0#{minutes % 60}m" : "#{minutes}m" if minutes
    facts = [title.genres&.split(",")&.join(", "), runtime].compact_blank
    tag.div(facts.join(" · "), class: "facts") if facts.any?
  end
end
