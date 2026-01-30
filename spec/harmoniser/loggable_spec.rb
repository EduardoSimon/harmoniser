require "harmoniser/loggable"

RSpec.describe Harmoniser::Loggable do
  subject do
    Class.new do
      extend Harmoniser::Loggable
      extend Harmoniser::Configurable
    end
  end

  let(:custom_logger) { Logger.new(IO::NULL) }

  # Clean up memoized logger between tests
  after(:each) do
    subject.remove_instance_variable(:@logger) if subject.instance_variable_defined?(:@logger)
    subject.remove_instance_variable(:@configuration) if subject.instance_variable_defined?(:@configuration)
  end

  describe "when logger is not provided in the configuration" do
    it "uses the default instance" do
      result = subject.logger

      expect(result).to be_an_instance_of(Logger)
      expect(result.progname).to eq("harmoniser@#{Harmoniser::VERSION}")
    end

    it "logs to stdout by default" do
      logger = subject.logger
      logdev = logger.instance_variable_get(:@logdev)

      expect(logdev.dev).to eq($stdout)
    end
  end

  describe "when logger is provided in the configuration" do
    before do
      subject.configure do |config|
        config.logger = custom_logger
      end
    end

    it "uses the instance provided" do
      result = subject.logger

      expect(result).to eq(custom_logger)
    end

    it "does not create a default logger" do
      expect(Logger).not_to receive(:new)

      subject.logger
    end

    it "does not create multiple instances on repeated access" do
      allow(Logger).to receive(:new).and_call_original

      5.times { subject.logger }

      expect(Logger).to have_received(:new).at_most(:once)
    end

    context "when logger is nil in configuration" do
      it "falls back to default logger" do
        subject.configure { |c| c.logger = nil }

        expect(subject.logger).to be_an_instance_of(Logger)
        expect(subject.logger.progname).to eq("harmoniser@#{Harmoniser::VERSION}")
      end
    end

    context "with a custom logger class" do
      let(:custom_logger_class) do
        Class.new do
          def info(msg); end
          def debug(msg); end
          def error(msg); end
          def warn(msg); end
        end
      end

      it "accepts any object that responds to logger methods" do
        custom = custom_logger_class.new
        subject.configure { |c| c.logger = custom }

        expect(subject.logger).to eq(custom)
      end
    end
  end

  describe "when configuration is changed after logger is accessed" do
    it "returns the new logger from updated configuration" do
      first_logger = subject.logger
      expect(first_logger).to be_an_instance_of(Logger)

      # Reconfigure with custom logger
      subject.configure do |config|
        config.logger = custom_logger
      end

      second_logger = subject.logger
      expect(second_logger).to eq(custom_logger)
      expect(second_logger.object_id).not_to eq(first_logger.object_id)
    end
  end

  describe ".logger" do
    it "returns an instance of Logger" do
      result = subject.logger

      expect(result).to be_an_instance_of(Logger)
    end

    it "logger instance is memoized" do
      result = subject.logger
      result2 = subject.logger

      expect(result.object_id).to eq(result2.object_id)
    end

    context "thread safety" do
      it "returns the same logger instance across multiple threads" do
        threads = []
        logger_ids = []
        mutex = Mutex.new

        10.times do
          threads << Thread.new do
            logger = subject.logger
            mutex.synchronize { logger_ids << logger.object_id }
          end
        end

        threads.each(&:join)

        expect(logger_ids.uniq.size).to eq(1)
      end

      it "does not create multiple loggers in race condition" do
        # This test ensures ||= is protected by mutex
        allow(Logger).to receive(:new).and_call_original

        threads = 10.times.map do
          Thread.new { subject.logger }
        end

        threads.each(&:join)

        # Logger.new should be called exactly once despite 10 threads
        expect(Logger).to have_received(:new).once
      end
    end

    context "when accessed before configure is called" do
      it "returns the default logger without raising an error" do
        # Don't call configure first
        expect { subject.logger }.not_to raise_error
        expect(subject.logger).to be_an_instance_of(Logger)
      end
    end
  end

  describe "integration with Connection" do
    let(:connection_opts) do
      {
        host: "localhost",
        port: 5672,
        username: "guest",
        password: "guest"
      }
    end

    context "when global logger is configured" do
      before do
        Harmoniser.configure do |config|
          config.logger = custom_logger
          config.connection_opts = connection_opts
        end
      end

      after do
        # Clean up Harmoniser module state
        Harmoniser.remove_instance_variable(:@logger) if Harmoniser.instance_variable_defined?(:@logger)
        Harmoniser.remove_instance_variable(:@configuration) if Harmoniser.instance_variable_defined?(:@configuration)
      end

      it "connection uses the global logger by default" do
        connection = Harmoniser::Connection.new(connection_opts)

        expect(connection.instance_variable_get(:@logger)).to eq(custom_logger)
      end

      it "connection can override with its own logger" do
        override_logger = Logger.new(StringIO.new)
        connection = Harmoniser::Connection.new(
          connection_opts,
          logger: override_logger
        )

        expect(connection.instance_variable_get(:@logger)).to eq(override_logger)
      end
    end
  end

  describe "logging behavior" do
    let(:string_io) { StringIO.new }
    let(:test_logger) { Logger.new(string_io) }

    before do
      subject.configure do |config|
        config.logger = test_logger
      end
    end

    it "actually logs messages to the configured logger" do
      subject.logger.info("test message")

      expect(string_io.string).to include("test message")
    end

    it "respects logger level" do
      test_logger.level = Logger::ERROR
      subject.logger.info("should not appear")
      subject.logger.error("should appear")

      expect(string_io.string).not_to include("should not appear")
      expect(string_io.string).to include("should appear")
    end

    it "preserves logger formatting" do
      test_logger.formatter = proc do |severity, datetime, progname, msg|
        "CUSTOM: #{msg}\n"
      end

      subject.logger.info("test")

      expect(string_io.string).to include("CUSTOM: test")
    end
  end

  describe "logger progname" do
    it "includes the harmoniser version in default logger" do
      logger = subject.logger
      expect(logger.progname).to match(/harmoniser@\d+\.\d+\.\d+/)
    end

    it "preserves custom logger progname" do
      custom = Logger.new(IO::NULL, progname: "my-app")
      subject.configure { |c| c.logger = custom }

      expect(subject.logger.progname).to eq("my-app")
    end
  end
end
