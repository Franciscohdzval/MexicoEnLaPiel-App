CREATE TABLE IF NOT EXISTS users(id TEXT PRIMARY KEY, email TEXT UNIQUE NOT NULL,
      password TEXT NOT NULL, name TEXT NOT NULL, handle TEXT NOT NULL, bio TEXT DEFAULT '',
      city TEXT DEFAULT '', website TEXT DEFAULT '', state TEXT DEFAULT '{}');
    CREATE TABLE IF NOT EXISTS sessions(token TEXT PRIMARY KEY, user_id TEXT REFERENCES users(id) ON DELETE CASCADE,
      expires INTEGER NOT NULL);
    CREATE TABLE IF NOT EXISTS posts(id TEXT PRIMARY KEY, user_id TEXT REFERENCES users(id) ON DELETE CASCADE,
      payload TEXT NOT NULL, image BLOB, status TEXT NOT NULL, created INTEGER NOT NULL,
      builtin INTEGER NOT NULL DEFAULT 0, sponsored INTEGER NOT NULL DEFAULT 0, sponsor_url TEXT DEFAULT '');
    CREATE TABLE IF NOT EXISTS likes(post_id TEXT REFERENCES posts(id) ON DELETE CASCADE,
      user_id TEXT REFERENCES users(id) ON DELETE CASCADE, PRIMARY KEY(post_id,user_id));
    CREATE TABLE IF NOT EXISTS comments(id TEXT PRIMARY KEY, post_id TEXT REFERENCES posts(id) ON DELETE CASCADE,
      user_id TEXT REFERENCES users(id) ON DELETE CASCADE, message TEXT NOT NULL, created INTEGER NOT NULL);
    CREATE TABLE IF NOT EXISTS reports(id TEXT PRIMARY KEY, post_id TEXT REFERENCES posts(id) ON DELETE CASCADE,
      user_id TEXT REFERENCES users(id) ON DELETE CASCADE, reason TEXT NOT NULL, created INTEGER NOT NULL);
    CREATE TABLE IF NOT EXISTS comment_reports(id TEXT PRIMARY KEY, comment_id TEXT REFERENCES comments(id) ON DELETE CASCADE,
      user_id TEXT REFERENCES users(id) ON DELETE CASCADE, reason TEXT NOT NULL, created INTEGER NOT NULL);
    CREATE TABLE IF NOT EXISTS blocks(user_id TEXT REFERENCES users(id) ON DELETE CASCADE,
      blocked_id TEXT REFERENCES users(id) ON DELETE CASCADE, PRIMARY KEY(user_id,blocked_id));
    CREATE TABLE IF NOT EXISTS reset_tokens(token TEXT PRIMARY KEY, user_id TEXT REFERENCES users(id) ON DELETE CASCADE,
      expires INTEGER NOT NULL);
    CREATE TABLE IF NOT EXISTS follows(follower_id TEXT REFERENCES users(id) ON DELETE CASCADE,
      followed_id TEXT REFERENCES users(id) ON DELETE CASCADE, PRIMARY KEY(follower_id,followed_id));
    CREATE TABLE IF NOT EXISTS attempts(key TEXT PRIMARY KEY, count INTEGER NOT NULL, since INTEGER NOT NULL);
CREATE INDEX IF NOT EXISTS attempts_since ON attempts(since);
    CREATE UNIQUE INDEX IF NOT EXISTS unique_user_handle ON users(lower(handle));

    CREATE TABLE IF NOT EXISTS moderators(user_id TEXT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE);
    CREATE TABLE IF NOT EXISTS moderation_decisions(id TEXT PRIMARY KEY, post_id TEXT REFERENCES posts(id) ON DELETE CASCADE,
      moderator_id TEXT REFERENCES users(id) ON DELETE SET NULL, decision TEXT NOT NULL, created INTEGER NOT NULL);

CREATE TABLE IF NOT EXISTS shared_experiences(id TEXT PRIMARY KEY,
      post_id TEXT NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
      user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      message TEXT NOT NULL DEFAULT '', rating INTEGER, location TEXT, image BLOB,
      status TEXT NOT NULL DEFAULT 'pending', created INTEGER NOT NULL);
CREATE INDEX IF NOT EXISTS shared_experiences_post ON shared_experiences(post_id,status);
CREATE INDEX IF NOT EXISTS shared_experiences_rating ON shared_experiences(status,created);

CREATE TABLE IF NOT EXISTS origin_proposals(id TEXT PRIMARY KEY,
      post_id TEXT NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
      user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      location TEXT NOT NULL, message TEXT NOT NULL,
      status TEXT NOT NULL DEFAULT 'pending', created INTEGER NOT NULL);
CREATE INDEX IF NOT EXISTS origin_proposals_post ON origin_proposals(post_id,status);

CREATE TABLE IF NOT EXISTS user_avatars(user_id TEXT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
      preset TEXT NOT NULL DEFAULT 'mapache', image BLOB, pending_image BLOB);
