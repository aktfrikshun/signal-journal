module Ai
  class SignalReviewService
    def self.review(signals:)
      new(signals).review
    end

    def initialize(signals)
      @signals = signals
    end

    def review
      return @signals unless enabled?

      begin
        enrich_with_ai(@signals)
      rescue StandardError => e
        Rails.logger.warn("AI signal review failed: #{e.message}")
        @signals
      end
    end

    private

    def enabled?
      ENV["ANALYSIS_AI_ENABLED"].to_s.downcase == "true" && ENV["OPENAI_API_KEY"].present?
    end

    def enrich_with_ai(signals)
      payload = prepare_payload(signals)
      response = call_openai(payload)
      return signals if response.blank?

      ai_results = parse_response(response[:content])
      merge_results(signals, ai_results, response)
    end

    def prepare_payload(signals)
      {
        analysis_date: Date.current.iso8601,
        policy: {
          objective: "Decision support for imported trading signals",
          constraints: [
            "Be conservative",
            "This is not financial advice",
            "Prefer watch over buy_now when unclear",
            "Respect missing data and open trades"
          ]
        },
        signals: signals.map do |signal|
        {
          signal_recommendation_id: signal[:signal_recommendation_id],
          symbol: signal[:symbol],
          recommendation_date: signal[:recommendation_date],
          entry_score: signal[:entry_score],
          win_rate: signal[:win_rate],
          analyst_upside: signal[:analyst_upside],
          chartinglens_entry_price: signal[:chartinglens_entry_price],
          target_price: signal[:target_price],
          stop_loss_price: signal[:stop_loss_price],
          support_price: signal[:support_price],
          resistance_price: signal[:resistance_price],
          held_days: signal[:held_days],
          last_price: signal[:last_price],
          paper_return_pct: signal[:paper_return_pct],
          reward_risk_ratio: signal[:reward_risk_ratio],
          deterministic_score: signal[:deterministic_score],
          deterministic_recommendation: signal[:recommendation],
          has_open_trade: signal[:has_open_trade],
          missing_fields: signal[:missing_fields]
        }
        end
      }
    end

    def build_instructions
      <<~PROMPT
        You are reviewing imported stock signals for decision support. This is not financial advice.
        Be conservative. Prefer "watch" over "buy_now" when the case is unclear.
        Treat the deterministic score as the primary signal and only soften or downgrade when risk or uncertainty is elevated.
        If key data is missing or an open trade already exists, avoid aggressive recommendations.

        Return only a JSON array. Each item must include:
        - signal_recommendation_id
        - recommendation: "buy_now", "watch", or "skip"
        - confidence: "high", "medium", or "low"
        - summary
        - good_reasons: array of short strings
        - bad_reasons: array of short strings
        - what_to_watch: array of short strings
      PROMPT
    end

    def call_openai(payload)
      require "net/http"
      require "json"

      uri = URI("https://api.openai.com/v1/chat/completions")
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = true

      request = Net::HTTP::Post.new(uri.path, {
        "Content-Type" => "application/json",
        "Authorization" => "Bearer #{ENV["OPENAI_API_KEY"]}"
      })

      request_body = {
        model: ENV["OPENAI_MODEL"] || "gpt-4.1-mini",
        messages: [
          {
            role: "system",
            content: build_instructions
          },
          {
            role: "user",
            content: payload.to_json
          }
        ],
        temperature: 0.2,
        max_tokens: 2000
      }

      request.body = request_body.to_json
      response = http.request(request)
      return nil unless response.is_a?(Net::HTTPSuccess)

      body = JSON.parse(response.body)
      {
        raw_response: response.body,
        ai_model_name: body["model"],
        content: body.dig("choices", 0, "message", "content")
      }
    rescue StandardError => e
      Rails.logger.error("OpenAI API call failed: #{e.message}")
      nil
    end

    def parse_response(response)
      return [] if response.blank?

      begin
        json_match = response.match(/\[[\s\S]*\]/)
        return [] if json_match.blank?

        JSON.parse(json_match[0])
      rescue StandardError => e
        Rails.logger.error("Failed to parse AI response: #{e.message}")
        []
      end
    end

    def merge_results(signals, ai_results, response)
      signals.each do |signal|
        ai_data = ai_results.find { |r| r["signal_recommendation_id"].to_i == signal[:signal_recommendation_id].to_i }
        next unless ai_data

        signal[:recommendation] = ai_data["recommendation"] if ai_data["recommendation"].present?
        signal[:confidence] = ai_data["confidence"] if ai_data["confidence"].present?
        signal[:summary] = ai_data["summary"] if ai_data["summary"].present?
        signal[:good_reasons] = Array(ai_data["good_reasons"]) if ai_data["good_reasons"].present?
        signal[:bad_reasons] = Array(ai_data["bad_reasons"]) if ai_data["bad_reasons"].present?
        signal[:what_to_watch] = Array(ai_data["what_to_watch"]) if ai_data["what_to_watch"].present?
        signal[:source] = "rules+ai"
        signal[:ai_model_name] = response[:ai_model_name]
        signal[:raw_response] = response[:raw_response]
        signal[:metadata] = signal[:metadata].merge(ai_reviewed: true)
      end

      signals
    end
  end
end
