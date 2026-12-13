require 'webrick'
require 'json'
require 'pstore'
require 'fileutils'
require 'securerandom'
require 'openssl'
require 'digest'
require 'uri'

class SpaceApp
  DEFAULT_PROMPT = "enter a word to say how you're feeling when you're entering this space".freeze
  MAX_PROMPT_LENGTH = 250
  MAX_WORDS = 500
  SESSION_AGE = 12 * 60 * 60
  COOKIE_NAME = 'space_admin'
  ROOT = File.expand_path(__dir__)
  STATIC = {
    '/' => ['index.html', 'text/html; charset=utf-8'],
    '/admin' => ['admin.html', 'text/html; charset=utf-8'],
    '/admin/' => ['admin.html', 'text/html; charset=utf-8'],
    '/style.css' => ['style.css', 'text/css; charset=utf-8'],
    '/app.js' => ['app.js', 'text/javascript; charset=utf-8'],
    '/admin.js' => ['admin.js', 'text/javascript; charset=utf-8'],
    '/favicon.svg' => ['favicon.svg', 'image/svg+xml']
  }.freeze

  def initialize(password:, path:, secure: false)
    raise ArgumentError, 'Set ADMIN_PASSWORD to a nonempty secret.' if password.empty?
    @password_hash = Digest::SHA256.digest(password)
    @secure = secure
    FileUtils.mkdir_p(File.dirname(path))
    @store = PStore.new(path, true)
    @store.ultra_safe = true
    @mutex = Mutex.new
    @sessions = {}
    @attempts = []
  end

  def call(req, res)
    res['Cache-Control'] = 'no-store'
    res['X-Content-Type-Options'] = 'nosniff'
    res['X-Frame-Options'] = 'DENY'
    res['Referrer-Policy'] = 'no-referrer'
    res['Content-Security-Policy'] = "default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self'; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'self'"
    method = req.request_method
    path = req.path
    if method == 'GET' && STATIC.key?(path)
      file, type = STATIC.fetch(path)
      res['Content-Type'] = type
      res.body = File.read(File.join(ROOT, 'public', file))
      return
    end
    if method == 'GET' && path == '/health'
      return json(res, 200, { ok: true })
    end
    if method == 'POST'
      return json(res, 403, { error: 'Request not allowed.' }) unless same_origin?(req)
      return json(res, 415, { error: 'Expected JSON.' }) unless req['content-type'].to_s.split(';').first == 'application/json'
      return json(res, 413, { error: 'Request is too large.' }) if req.body.to_s.bytesize > 2048
    end
    case [method, path]
    when ['GET', '/api/words']
      json(res, 200, snapshot)
    when ['POST', '/api/words']
      data = parse(req)
      word = normalize(data['word'])
      return json(res, 422, { error: 'Please enter one word, up to 30 characters.' }) unless word
      result = @store.transaction do
        words = @store[:words] || {}
        if !words.key?(word) && words.size >= MAX_WORDS
          nil
        else
          words[word] = words.fetch(word, 0) + 1
          @store[:words] = words
          @store[:version] = (@store[:version] || 0) + 1
          read_state
        end
      end
      result ? json(res, 200, result) : json(res, 422, { error: 'The cloud is full. Ask your facilitator to reset it.' })
    when ['POST', '/api/admin/login']
      data = parse(req)
      now = Time.now.to_i
      result = @mutex.synchronize do
        @attempts.reject! { |t| t <= now - 60 }
        @sessions.delete_if { |_k, v| v[:expires] <= now }
        if @attempts.size >= 10
          :limited
        elsif !data['password'].is_a?(String) || !OpenSSL.fixed_length_secure_compare(Digest::SHA256.digest(data['password']), @password_hash)
          @attempts << now
          :invalid
        else
          @attempts.clear
          @sessions.delete(session_key(req))
          token = SecureRandom.hex(32)
          session = { csrf: SecureRandom.hex(32), expires: now + SESSION_AGE }
          @sessions[token] = session
          [token, session]
        end
      end
      return json(res, 429, { error: 'Too many attempts. Try again in a minute.' }) if result == :limited
      return json(res, 401, { error: 'That password does not match.' }) if result == :invalid
      token, session = result
      set_cookie(res, token, SESSION_AGE)
      json(res, 200, { csrf: session[:csrf] }.merge(snapshot))
    when ['GET', '/api/admin/status']
      session = authenticate(req)
      return json(res, 401, { error: 'Please sign in.' }) unless session
      json(res, 200, { csrf: session[:csrf] }.merge(snapshot))
    when ['POST', '/api/admin/reset'], ['POST', '/api/admin/logout'], ['POST', '/api/admin/prompt']
      session = authenticate(req)
      return json(res, 401, { error: 'Please sign in.' }) unless session
      csrf = req['x-csrf-token'].to_s
      return json(res, 403, { error: 'Invalid security token. Reload the page.' }) unless csrf.bytesize == session[:csrf].bytesize && OpenSSL.fixed_length_secure_compare(csrf, session[:csrf])
      if path.end_with?('/prompt')
        data = parse(req)
        prompt = data['prompt']
        return json(res, 422, { error: 'Enter a prompt between 1 and 250 characters.' }) unless prompt.is_a?(String) && prompt.valid_encoding?
        prompt = prompt.strip
        return json(res, 422, { error: 'Enter a prompt between 1 and 250 characters.' }) unless prompt.length.between?(1, MAX_PROMPT_LENGTH)
        result = @store.transaction do
          @store[:prompt] = prompt
          @store[:version] = (@store[:version] || 0) + 1
          read_state
        end
        json(res, 200, result)
      elsif path.end_with?('/reset')
        result = @store.transaction do
          @store[:words] = {}
          @store[:version] = (@store[:version] || 0) + 1
          @store[:round] = (@store[:round] || 0) + 1
          read_state
        end
        json(res, 200, result)
      else
        @mutex.synchronize { @sessions.delete(session_key(req)) }
        set_cookie(res, '', 0)
        json(res, 200, { ok: true })
      end
    else
      json(res, 404, { error: 'Not found.' })
    end
  rescue JSON::ParserError, TypeError
    json(res, 400, { error: 'Invalid request.' })
  rescue StandardError => e
    warn "Request failed: #{e.class}"
    json(res, 500, { error: 'Something went wrong. Please try again.' })
  end

  private

  def json(res, status, value)
    res.status = status
    res['Content-Type'] = 'application/json; charset=utf-8'
    res.body = JSON.generate(value)
  end

  def parse(req)
    data = JSON.parse(req.body.to_s)
    raise TypeError unless data.is_a?(Hash)
    data
  end

  def normalize(value)
    return unless value.is_a?(String) && value.valid_encoding?
    word = value.unicode_normalize(:nfkc).strip.downcase
    return unless word.length.between?(1, 30)
    # Unicode letters/marks, numbers, and internal apostrophes or hyphens.
    return unless /\A[\p{L}\p{N}][\p{L}\p{M}\p{N}]*(?:[-'’][\p{L}\p{N}][\p{L}\p{M}\p{N}]*)*\z/u.match?(word)
    word.tr('’', "'")
  end

  def read_state
    words = @store[:words] || {}
    { version: @store[:version] || 0, round: @store[:round] || 0,
      prompt: @store[:prompt] || DEFAULT_PROMPT, total: words.values.sum, words: words.sort_by { |word, count| [-count, word] }.map { |word, count| { word: word, count: count } } }
  end

  def snapshot
    @store.transaction(true) { read_state }
  end

  def session_key(req)
    req.cookies.find { |c| c.name == COOKIE_NAME }&.value.to_s
  end

  def authenticate(req)
    @mutex.synchronize do
      now = Time.now.to_i
      @sessions.delete_if { |_k, v| v[:expires] <= now }
      @sessions[session_key(req)]
    end
  end

  def set_cookie(res, value, age)
    res['Set-Cookie'] = "#{COOKIE_NAME}=#{value}; Path=/; Max-Age=#{age}; HttpOnly; SameSite=Strict#{'; Secure' if @secure}"
  end

  def same_origin?(req)
    return false if req['sec-fetch-site'] == 'cross-site'
    origin = req['origin']
    return true if origin.nil? || origin.empty?
    uri = URI.parse(origin)
    return false unless %w[http https].include?(uri.scheme)
    # Render terminates TLS before forwarding the request, but preserves Host.
    host = req['host'].to_s.downcase
    authority = uri.host.to_s.downcase
    port = uri.port
    authority += ":#{port}" unless (uri.scheme == 'https' && port == 443) || (uri.scheme == 'http' && port == 80)
    authority == host && (!@secure || uri.scheme == 'https')
  rescue URI::InvalidURIError
    false
  end
end

if $PROGRAM_NAME == __FILE__
  app = SpaceApp.new(password: ENV.fetch('ADMIN_PASSWORD', ''),
                     path: ENV.fetch('DATA_PATH', File.join(__dir__, 'data', 'words.pstore')),
                     secure: ENV['RENDER'] == 'true' || ENV['SECURE_COOKIES'] == 'true')
  server = WEBrick::HTTPServer.new(Port: Integer(ENV.fetch('PORT', '3000')), BindAddress: '0.0.0.0',
    AccessLog: [], Logger: WEBrick::Log.new($stderr, WEBrick::Log::WARN), MaxClients: 64, RequestTimeout: 15)
  server.mount_proc('/') { |req, res| app.call(req, res) }
  %w[INT TERM].each { |signal| trap(signal) { server.shutdown } }
  server.start
end
