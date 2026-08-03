# frozen_string_literal: true

RSpec.describe TWPipeline do
  it "has a version number" do
    expect(TWPipeline::VERSION).to(match(/\A\d+\.\d+\.\d+\z/))
  end

  describe "stage registry" do
    it "orders the nine stages" do
      expect(TWPipeline::Stage.ordered.map(&:slug)).to(
        eq(
          %w[01_ingest 02_normalize 03_segment 04_script 05_lexicon 06_evidence 07_dedup 08_tokenize 09_count]
        )
      )
    end

    it "resolves a stage without its number" do
      expect(TWPipeline::Stage.lookup("script")).to(eq(TWPipeline::Stages::Script))
    end

    it "raises a typed error for an unknown stage" do
      expect { TWPipeline::Stage.lookup("nonsense") }.to(raise_error(TWPipeline::Error))
    end
  end

  describe "JSONL contract" do
    it "raises a typed error on malformed input" do
      expect { TWPipeline::Jsonl.parse("{broken") }.to(raise_error(TWPipeline::Error))
    end
  end
end
