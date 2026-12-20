module PrompterMcp
  # Raised by tools for problems the client can fix; the message is returned to it
  class InvalidRequest < StandardError; end
end
