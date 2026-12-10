module Crystalline
  # Base error class for all failures raised by `Crystalline`.
  class Error < Exception
  end

  # Raised when loading, parsing, or validating a `*.cryst.yml` recipe fails.
  class RecipeError < Error
  end

  # Raised when procedural geometry synthesis fails or encounters an unknown generator.
  class GeneratorError < Error
  end

  # Raised when writing or serializing a binary glTF 2.0 (`.glb`) file fails.
  class ExportError < Error
  end
end
