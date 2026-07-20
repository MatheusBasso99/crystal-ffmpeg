module FFMPEG
  # An exact, immutable rational number used for frame rates and aspect ratios,
  # mirroring Ruby's `Rational` semantics for the values ffprobe reports
  # (e.g. `30000/1001`, `16/9`).
  #
  # Values are reduced to lowest terms on construction and the sign is
  # normalized onto the numerator, so `Rational.new(-16, -9)` equals
  # `Rational.new(16, 9)` and `Rational.new(2, -4)` prints `-1/2`.
  struct Rational
    include Comparable(Rational)

    # The reduced numerator (carries the sign).
    getter numerator : Int64

    # The reduced denominator (always positive).
    getter denominator : Int64

    # Parses a string like `"30000/1001"` or `"25"` into a `Rational`.
    #
    # Raises `ArgumentError` when the string is not a valid rational or the
    # denominator is zero (e.g. ffprobe's `"0/0"` placeholder).
    def self.parse(string : String) : Rational
      parse?(string) || raise ArgumentError.new("Invalid rational: #{string.inspect}")
    end

    # Like `.parse`, but returns `nil` instead of raising on invalid input.
    def self.parse?(string : String) : Rational?
      numerator, separator, denominator = string.partition('/')
      value = numerator.to_i64?
      return unless value
      return new(value) if separator.empty?

      divisor = denominator.to_i64?
      return if divisor.nil? || divisor.zero?

      new(value, divisor)
    end

    # Creates a rational from a *numerator* and *denominator*,
    # reducing to lowest terms and normalizing the sign.
    #
    # Raises `DivisionByZeroError` when *denominator* is zero.
    def initialize(numerator : Int, denominator : Int = 1)
      raise DivisionByZeroError.new if denominator.zero?

      value = numerator.to_i64
      divisor = denominator.to_i64
      if divisor < 0
        value = -value
        divisor = -divisor
      end

      gcd = value.gcd(divisor)
      if gcd > 1
        value = value // gcd
        divisor = divisor // gcd
      end

      @numerator = value
      @denominator = divisor
    end

    # Returns the sum of `self` and *other*.
    def +(other : Rational) : Rational
      Rational.new((@numerator * other.denominator) + (other.numerator * @denominator), @denominator * other.denominator)
    end

    # :ditto:
    def +(other : Int) : Rational
      self + Rational.new(other)
    end

    # Returns the difference between `self` and *other*.
    def -(other : Rational) : Rational
      Rational.new((@numerator * other.denominator) - (other.numerator * @denominator), @denominator * other.denominator)
    end

    # :ditto:
    def -(other : Int) : Rational
      self - Rational.new(other)
    end

    # Returns the product of `self` and *other*.
    def *(other : Rational) : Rational
      Rational.new(@numerator * other.numerator, @denominator * other.denominator)
    end

    # :ditto:
    def *(other : Int) : Rational
      self * Rational.new(other)
    end

    # Returns the quotient of `self` and *other*.
    #
    # Raises `DivisionByZeroError` when *other* is zero.
    def /(other : Rational) : Rational
      raise DivisionByZeroError.new if other.zero?

      Rational.new(@numerator * other.denominator, @denominator * other.numerator)
    end

    # :ditto:
    def /(other : Int) : Rational
      self / Rational.new(other)
    end

    # Returns the negation of `self`.
    def - : Rational
      Rational.new(-@numerator, @denominator)
    end

    # Returns the absolute value of `self`.
    def abs : Rational
      Rational.new(@numerator.abs, @denominator)
    end

    # Returns the multiplicative inverse of `self` (numerator and denominator swapped).
    #
    # Raises `DivisionByZeroError` when `self` is zero.
    def inverse : Rational
      Rational.new(@denominator, @numerator)
    end

    # Returns `true` when the numerator is zero.
    def zero? : Bool
      @numerator.zero?
    end

    # Returns `true` when `self` is greater than zero.
    def positive? : Bool
      @numerator > 0
    end

    # Returns `true` when `self` is less than zero.
    def negative? : Bool
      @numerator < 0
    end

    # Compares `self` against another `Rational` exactly (by cross-multiplication).
    def <=>(other : Rational) : Int32
      (@numerator.to_i128 * other.denominator) <=> (other.numerator.to_i128 * @denominator)
    end

    # Compares `self` against an integer exactly.
    def <=>(other : Int) : Int32
      @numerator.to_i128 <=> (other.to_i128 * @denominator)
    end

    # Compares `self` against a float via `#to_f`
    # (`nil` when *other* is NaN).
    def <=>(other : Float) : Int32?
      to_f <=> other.to_f64
    end

    {% for operator in %w[< <= > >=] %}
      # Returns `true` when `self` is `{{ operator.id }}` *other*.
      def {{ operator.id }}(other : Int | Float) : Bool
        comparison = self <=> other
        !comparison.nil? && comparison.{{ operator.id }}(0)
      end
    {% end %}

    # Returns `true` when `self` exactly equals the integer *other*.
    def ==(other : Int) : Bool
      @denominator == 1 && @numerator == other
    end

    # Returns the value as a `Float64` (`30000/1001` => `29.97002997002997`).
    def to_f : Float64
      @numerator.to_f64 / @denominator
    end

    # :ditto:
    def to_f64 : Float64
      to_f
    end

    # Writes the rational as `"numerator/denominator"` (e.g. `"16/9"`, `"30000/1001"`).
    def to_s(io : ::IO) : Nil
      io << @numerator << '/' << @denominator
    end

    # :ditto:
    def inspect(io : ::IO) : Nil
      to_s(io)
    end
  end
end
