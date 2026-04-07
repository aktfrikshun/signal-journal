module Signals
  module Scoring
    # Lightweight value object that accumulates named score contributions and
    # exposes a clamped total. Scorers use it to make ranking composition explicit.
    class ScoreCard
      attr_reader :components, :minimum, :maximum

      def initialize(minimum: 0, maximum: 100)
        @components = []
        @minimum = minimum
        @maximum = maximum
      end

      def add(name, value)
        @components << { name: name, value: value.to_f }
        self
      end

      def total
        raw_total.clamp(minimum, maximum)
      end

      def raw_total
        components.sum { |component| component[:value] }
      end

      def to_h
        {
          total: total,
          raw_total: raw_total,
          components: components
        }
      end
    end
  end
end
