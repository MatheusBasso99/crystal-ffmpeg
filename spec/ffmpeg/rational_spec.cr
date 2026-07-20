require "../spec_helper"

describe FFMPEG::Rational do
  describe ".parse" do
    it "parses a fraction string" do
      rational = FFMPEG::Rational.parse("30000/1001")
      rational.numerator.should eq(30000)
      rational.denominator.should eq(1001)
    end

    it "parses a whole number string" do
      FFMPEG::Rational.parse("25").should eq(FFMPEG::Rational.new(25))
    end

    it "raises on invalid input" do
      expect_raises(ArgumentError, /invalid rational/i) do
        FFMPEG::Rational.parse("garbage")
      end
    end

    it "raises on a zero denominator" do
      expect_raises(ArgumentError, /invalid rational/i) do
        FFMPEG::Rational.parse("0/0")
      end
    end
  end

  describe ".parse?" do
    it "returns nil for invalid input" do
      FFMPEG::Rational.parse?("").should be_nil
      FFMPEG::Rational.parse?("x/2").should be_nil
      FFMPEG::Rational.parse?("2/x").should be_nil
      FFMPEG::Rational.parse?("0/0").should be_nil
    end

    it "parses zero rationals with a non-zero denominator" do
      FFMPEG::Rational.parse?("0/1").should eq(FFMPEG::Rational.new(0))
    end
  end

  describe ".new" do
    it "reduces to lowest terms" do
      rational = FFMPEG::Rational.new(32, 18)
      rational.numerator.should eq(16)
      rational.denominator.should eq(9)
    end

    it "normalizes the sign onto the numerator" do
      rational = FFMPEG::Rational.new(2, -4)
      rational.numerator.should eq(-1)
      rational.denominator.should eq(2)

      FFMPEG::Rational.new(-16, -9).should eq(FFMPEG::Rational.new(16, 9))
    end

    it "raises on a zero denominator" do
      expect_raises(DivisionByZeroError) do
        FFMPEG::Rational.new(1, 0)
      end
    end
  end

  describe "arithmetic" do
    it "adds" do
      (FFMPEG::Rational.new(1, 2) + FFMPEG::Rational.new(1, 3)).should eq(FFMPEG::Rational.new(5, 6))
      (FFMPEG::Rational.new(1, 2) + 1).should eq(FFMPEG::Rational.new(3, 2))
    end

    it "subtracts" do
      (FFMPEG::Rational.new(1, 2) - FFMPEG::Rational.new(1, 3)).should eq(FFMPEG::Rational.new(1, 6))
      (FFMPEG::Rational.new(3, 2) - 1).should eq(FFMPEG::Rational.new(1, 2))
    end

    it "multiplies" do
      (FFMPEG::Rational.new(2, 3) * FFMPEG::Rational.new(3, 4)).should eq(FFMPEG::Rational.new(1, 2))
      (FFMPEG::Rational.new(2, 3) * 3).should eq(FFMPEG::Rational.new(2))
    end

    it "divides" do
      (FFMPEG::Rational.new(1, 2) / FFMPEG::Rational.new(1, 4)).should eq(FFMPEG::Rational.new(2))
      (FFMPEG::Rational.new(1, 2) / 2).should eq(FFMPEG::Rational.new(1, 4))
    end

    it "raises when dividing by zero" do
      expect_raises(DivisionByZeroError) do
        FFMPEG::Rational.new(1, 2) / FFMPEG::Rational.new(0)
      end
    end

    it "negates" do
      (-FFMPEG::Rational.new(1, 2)).should eq(FFMPEG::Rational.new(-1, 2))
    end

    it "computes the absolute value" do
      FFMPEG::Rational.new(-1, 2).abs.should eq(FFMPEG::Rational.new(1, 2))
      FFMPEG::Rational.new(1, 2).abs.should eq(FFMPEG::Rational.new(1, 2))
    end

    it "inverts" do
      FFMPEG::Rational.new(16, 9).inverse.should eq(FFMPEG::Rational.new(9, 16))
    end

    it "raises when inverting zero" do
      expect_raises(DivisionByZeroError) do
        FFMPEG::Rational.new(0).inverse
      end
    end
  end

  describe "predicates" do
    it "answers zero?, positive? and negative?" do
      FFMPEG::Rational.new(0).zero?.should be_true
      FFMPEG::Rational.new(1).zero?.should be_false
      FFMPEG::Rational.new(1).positive?.should be_true
      FFMPEG::Rational.new(-1).positive?.should be_false
      FFMPEG::Rational.new(-1).negative?.should be_true
      FFMPEG::Rational.new(1).negative?.should be_false
    end
  end

  describe "comparisons" do
    it "compares rationals exactly" do
      (FFMPEG::Rational.new(1, 3) < FFMPEG::Rational.new(1, 2)).should be_true
      (FFMPEG::Rational.new(30000, 1001) < FFMPEG::Rational.new(30)).should be_true
      FFMPEG::Rational.new(16, 9).should eq(FFMPEG::Rational.new(32, 18))
    end

    it "compares against integers" do
      (FFMPEG::Rational.new(59, 2) > 29).should be_true
      (FFMPEG::Rational.new(59, 2) < 30).should be_true
      (FFMPEG::Rational.new(60) >= 60).should be_true
      (FFMPEG::Rational.new(60) <= 60).should be_true
      FFMPEG::Rational.new(30).should eq(30)
      FFMPEG::Rational.new(1, 2).should_not eq(30)
    end

    it "compares against floats" do
      (FFMPEG::Rational.new(1, 2) < 0.6).should be_true
      (FFMPEG::Rational.new(1, 2) > 0.4).should be_true
    end
  end

  describe "#to_f" do
    it "returns the float value" do
      FFMPEG::Rational.new(30000, 1001).to_f.should be_close(29.97, 0.001)
      FFMPEG::Rational.new(1, 2).to_f64.should eq(0.5)
    end
  end

  describe "#to_s" do
    it "prints numerator/denominator" do
      FFMPEG::Rational.new(16, 9).to_s.should eq("16/9")
      FFMPEG::Rational.new(30).to_s.should eq("30/1")
      FFMPEG::Rational.new(30000, 1001).inspect.should eq("30000/1001")
    end
  end
end
