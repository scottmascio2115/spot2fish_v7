class AiUsageError < StandardError
  def initialize(msg = "AI usage limit exceeded")
    super(msg)
  end
end
