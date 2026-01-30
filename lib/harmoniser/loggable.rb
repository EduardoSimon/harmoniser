require "logger"
require "harmoniser/version"

module Harmoniser
    module Loggable
      LOGGER_MUTEX = Mutex.new
      private_constant :LOGGER_MUTEX

      def logger
        return @logger if defined?(@logger) && @logger

        LOGGER_MUTEX.synchronize do
          return @logger if defined?(@logger) && @logger
          config = instance_variable_defined?(:@configuration) && @configuration ? configuration : default_configuration
          @logger = config.logger || default_logger
        end
      end

      private

      def default_logger
        Logger.new($stdout, progname: "harmoniser@#{VERSION}")
      end
    end
  end
