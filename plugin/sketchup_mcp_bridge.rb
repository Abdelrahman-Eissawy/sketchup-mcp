# SketchUp MCP Bridge: lets a local MCP server (and so Claude) run Ruby inside SketchUp.
# It listens on 127.0.0.1 only and needs a token that is stored in your own user profile:
#   %APPDATA%\SketchUpMcpBridge\port.txt, token.txt
# SketchUp runs Ruby on its main thread, so the bridge never blocks: a UI timer polls the socket ten times a second.
require 'sketchup.rb'
require 'socket'
require 'json'
require 'securerandom'
require 'stringio'
require 'fileutils'

module SketchUpMcpBridge
  VERSION = '1.0.0'.freeze
  DIR = File.join(ENV['APPDATA'] || Dir.home, 'SketchUpMcpBridge')
  PORTS = (47950..47969).freeze

  @server = nil
  @clients = []
  @busy = false

  def self.start
    return if @server
    FileUtils.mkdir_p(DIR)
    token_file = File.join(DIR, 'token.txt')
    File.write(token_file, SecureRandom.hex(32)) unless File.exist?(token_file)
    @token = File.read(token_file).strip
    PORTS.each do |port|
      begin
        @server = TCPServer.new('127.0.0.1', port)
        @port = port
        break
      rescue StandardError
        @server = nil
      end
    end
    unless @server
      puts '[SketchUp MCP Bridge] no free port between 47950 and 47969'
      return
    end
    File.write(File.join(DIR, 'port.txt'), @port.to_s)
    @timer = UI.start_timer(0.1, true) { tick }
    puts "[SketchUp MCP Bridge] #{VERSION} listening on 127.0.0.1:#{@port}"
  end

  def self.stop
    UI.stop_timer(@timer) if @timer
    @clients.each { |c| c[:sock].close rescue nil }
    @clients = []
    @server.close rescue nil
    @server = nil
    File.delete(File.join(DIR, 'port.txt')) rescue nil
  end

  def self.running?
    !@server.nil?
  end

  def self.port
    @port
  end

  # One pass: take new connections, read what has arrived, answer complete requests.
  def self.tick
    return if @busy || @server.nil?   # a timer can fire again while a script or a dialog is still up
    @busy = true
    begin
      loop do
        begin
          sock = @server.accept_nonblock
        rescue IO::WaitReadable, Errno::EINTR
          break
        end
        @clients << { sock: sock, buf: String.new }
      end
      @clients.dup.each do |c|
        begin
          c[:buf] << c[:sock].read_nonblock(1 << 20)
        rescue IO::WaitReadable, Errno::EINTR
          next
        rescue StandardError   # closed by the other side
          drop(c)
          next
        end
        i = c[:buf].index("\n")
        next unless i
        line = c[:buf][0...i].force_encoding('UTF-8')
        begin
          c[:sock].write(handle(line) + "\n")
        rescue StandardError
          nil
        end
        drop(c)
      end
    ensure
      @busy = false
    end
  end

  def self.drop(c)
    c[:sock].close rescue nil
    @clients.delete(c)
  end

  def self.handle(line)
    req = JSON.parse(line)
    return JSON.generate('error' => 'bad token') unless req['token'] == @token
    case req['op']
    when 'status' then JSON.generate(status)
    when 'eval' then JSON.generate(run(req['code'].to_s, req['undo_name']))
    else JSON.generate('error' => 'unknown op')
    end
  rescue Exception => e # rubocop:disable Lint/RescueException
    JSON.generate('error' => "#{e.class}: #{e.message}")
  end

  def self.status
    model = Sketchup.active_model
    info = { 'bridge' => VERSION, 'sketchup' => Sketchup.version, 'ruby' => RUBY_VERSION, 'port' => @port }
    if model
      info['model'] = {
        'title' => model.title, 'path' => model.path,
        'entities' => model.entities.length, 'selected' => model.selection.length,
        'layers_or_tags' => model.layers.length, 'component_definitions' => model.definitions.length,
        'materials' => model.materials.length, 'length_unit' => unit_name(model)
      }
    end
    info
  end

  def self.unit_name(model)
    %w[inches feet millimeters centimeters meters][model.options['UnitsOptions']['LengthUnit']] || 'unknown'
  rescue StandardError
    'unknown'
  end

  # Runs the code as one undo step. An error undoes whatever the code had changed so far.
  def self.run(code, undo_name)
    model = Sketchup.active_model
    out = StringIO.new
    old_stdout = $stdout
    $stdout = out
    started = false
    begin
      if model
        model.start_operation((undo_name || 'Claude').to_s, true)
        started = true
      end
      result = eval(code, TOPLEVEL_BINDING, 'claude') # rubocop:disable Security/Eval
      model.commit_operation if started
      { 'ok' => true, 'result' => plain(result, 0), 'output' => tail(out.string) }
    rescue Exception => e # rubocop:disable Lint/RescueException
      model.abort_operation if started
      trace = (e.backtrace || []).select { |l| l.start_with?('claude') }.first(5)
      { 'ok' => false, 'error' => "#{e.class}: #{e.message}", 'where' => trace, 'output' => tail(out.string),
        'note' => 'The changes from this run were undone.' }
    ensure
      $stdout = old_stdout
    end
  end

  def self.tail(s)
    s.length > 8000 ? s[-8000..-1] : s
  end

  # Turns a Ruby value into something JSON can carry.
  def self.plain(o, depth)
    return o.inspect if depth > 8
    case o
    when nil, true, false, String, Integer then o
    when Float then o.finite? ? o.to_f : nil   # a SketchUp Length is a Float in inches
    when Symbol then o.to_s
    when Geom::Point3d, Geom::Vector3d then o.to_a.map(&:to_f)
    when Hash then Hash[o.map { |k, v| [k.to_s, plain(v, depth + 1)] }]
    when Array then o.first(5000).map { |x| plain(x, depth + 1) }
    else
      o.respond_to?(:to_a) && !o.is_a?(Sketchup::Entity) && o.respond_to?(:each) ? o.to_a.first(5000).map { |x| plain(x, depth + 1) } : o.inspect
    end
  end

  unless file_loaded?(__FILE__)
    UI.menu('Extensions').add_item('Claude MCP Bridge status') do
      UI.messagebox(running? ? "SketchUp MCP Bridge #{VERSION}\nListening on 127.0.0.1:#{port}" : 'SketchUp MCP Bridge is not running.')
    end
    start
    file_loaded(__FILE__)
  end
end
