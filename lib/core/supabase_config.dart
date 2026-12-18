/// Supabase backend configuration — identical to the web app's client so the
/// native app talks to the same project, data and auth.
class SupabaseConfig {
  static const String url = 'https://oobjuoaobmgscfhjdtsm.supabase.co';
  static const String publishableKey =
      'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Im9vYmp1b2FvYm1nc2NmaGpkdHNtIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NTQ3NTY4MjYsImV4cCI6MjA3MDMzMjgyNn0.BfKc1xYr5CAeLtvDwGZVBmitNY7vsQlalJd0eqHXJjI';

  /// Canonical site URL used for share links (mirrors lyricShare.ts SITE_URL).
  static const String siteUrl = 'https://worshiplyrics.me';
}