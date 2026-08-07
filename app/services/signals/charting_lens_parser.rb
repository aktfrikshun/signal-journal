module Signals
  class ChartingLensParser
    def self.parse(text)
      return [] if text.blank?

      text = text.to_s.gsub("\r\n", "\n").gsub("\r", "\n")

      # Split text into individual signal blocks
      signal_blocks = split_into_signal_blocks(text)

      signal_blocks.map { |block| parse_single_signal(block) }.compact
    end

    private

    def self.split_into_signal_blocks(text)
      blocks = []
      current_block = []
      lines = text.split("\n").map(&:strip)
      has_signal_headers = lines.any? { |line| line.start_with?("Active - ") || line.start_with?("👀 Watch - ") }

      if has_signal_headers
        lines.each do |line|
          if line.start_with?("Active - ") || line.start_with?("👀 Watch - ")
            # Start of a new signal block
            blocks << current_block.join("\n") unless current_block.empty?
            current_block = [line]
          else
            current_block << line unless current_block.empty? || line.empty?
          end
        end
        # Add the last block
        blocks << current_block.join("\n") unless current_block.empty?
      else
        # No signal headers found, treat entire text as one signal block
        blocks << text
      end

      blocks.reject(&:empty?)
    end

    def self.parse_single_signal(text)
      return nil if text.blank?

      result = { signal_snapshot: text.strip }

      # Extract symbol - look for ticker symbols, preferring standalone ones after signal headers
      lines = text.split("\n").map(&:strip)
      symbol_candidates = lines.select { |line| line.match?(/^[A-Z]{1,5}$/) && line.length >= 2 }
      if symbol_candidates.any?
        # Prefer symbols that appear after common signal headers
        preferred_symbols = symbol_candidates.reverse.find { |s| s.match?(/^[A-Z]{2,5}$/) }
        result[:symbol] = preferred_symbols || symbol_candidates.last
      end

      # Entry score or CL Score
      if match = text.match(/(?:Entry Score|CL Score|Score):\s*(\d+(?:\.\d+)?)/i)
        result[:entry_score] = match[1].to_i
      end

      # Win rate / success rate
      if match = text.match(/(?:Win Rate|Success Rate|Historical):\s*(\d+(?:\.\d+)?)%/i)
        result[:win_rate] = match[1].to_f
      end

      # Analyst upside
      if match = text.match(/(?:Analyst Upside|Upside):\s*\+?(\d+(?:\.\d+)?)%/i)
        result[:analyst_upside] = match[1].to_f
      end

      # Held days
      if match = text.match(/(?:Held):\s*(\d+)d/i)
        result[:held_days] = match[1].to_i
      end

      # Entry price - look for "Entry: $X.XX" pattern
      if match = text.match(/(?:Entry):\s*\$?(\d+(?:\.\d+)?)/i)
        result[:chartinglens_entry_price] = match[1].to_f
      end

      # Target price - look for "TP: $X.XX" or "Target: $X.XX"
      if match = text.match(/(?:TP|Target):\s*\$?(\d+(?:\.\d+)?)/i)
        result[:target_price] = match[1].to_f
      end

      # Stop loss - look for "SL: $X.XX" or "Stop: $X.XX"
      if match = text.match(/(?:SL|Stop Loss|Stop):\s*\$?(\d+(?:\.\d+)?)/i)
        result[:stop_loss_price] = match[1].to_f
      end

      if support_price = extract_price(text, support_patterns)
        result[:support_price] = support_price
      end

      if resistance_price = extract_price(text, resistance_patterns)
        result[:resistance_price] = resistance_price
      end

      # Set source if we parsed anything meaningful
      result[:source] = "ChartingLens" if result.keys.size > 1 # More than just signal_snapshot

      result
    end

    def self.extract_price(text, patterns)
      patterns.each do |pattern|
        match = text.match(pattern)
        return match[1].to_f if match
      end

      nil
    end

    def self.support_patterns
      [
        /support at\s*\$?(\d+(?:\.\d+)?)/i,
        /above the support at\s*\$?(\d+(?:\.\d+)?)/i,
        /above the\s*\$?(\d+(?:\.\d+)?)\s+support/i,
        /near significant support at\s*\$?(\d+(?:\.\d+)?)/i,
        /just above the\s*\$?(\d+(?:\.\d+)?)\s+support/i,
        /support(?:\s*\(\d+ touches\))?.*?\$?(\d+(?:\.\d+)?)/i
      ]
    end

    def self.resistance_patterns
      [
        /breakout above\s*\$?(\d+(?:\.\d+)?)\s+resistance/i,
        /watch for a breakout above\s*\$?(\d+(?:\.\d+)?)\s+resistance/i,
        /push above\s*\$?(\d+(?:\.\d+)?)\s+resistance/i,
        /move above\s*\$?(\d+(?:\.\d+)?)\s+resistance/i,
        /clear\s*\$?(\d+(?:\.\d+)?)\s+resistance/i,
        /towards\s*\$?(\d+(?:\.\d+)?)\s+resistance/i,
        /resistance at\s*\$?(\d+(?:\.\d+)?)/i,
        /the next resistance at\s*\$?(\d+(?:\.\d+)?)/i,
        /distance to resistance at\s*\$?(\d+(?:\.\d+)?)/i
      ]
    end
  end
end
