require "spec"
require "file_utils"
require "../src/crystalline"
require "../src/crystalline/cli"

def with_temp_dir(& : String ->)
  dir = File.tempname("crystalline_spec")
  FileUtils.mkdir_p(dir)
  begin
    yield dir
  ensure
    FileUtils.rm_rf(dir)
  end
end
