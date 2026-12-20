module RatingsHelper
  # Header link sorting one of the two lists of the page, leaving the other one as it is
  def ratings_sort_link(label, column, sort_param:, anchor:)
    direction_param = :"#{sort_param}_direction"
    active = params[sort_param] == column
    descending = active && params[direction_param] == "desc"
    indicator = active ? tag.span(descending ? "▼" : "▲", class: "sort-indicator") : ""

    link_to ratings_list_path(sort_param => column, direction_param => active && !descending ? "desc" : "asc",
                              page: nil, anchor: anchor) do
      safe_join([label, " ", indicator])
    end
  end

  # The current page with some parameters changed (nil removes one)
  def ratings_list_path(anchor: nil, **changes)
    current = params.permit(:q, :page, :sort, :sort_direction, :results_sort, :results_sort_direction).to_h.symbolize_keys
    ratings_path(current.merge(changes).compact_blank.merge(anchor: anchor))
  end
end
