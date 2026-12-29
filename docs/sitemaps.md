# Cinegraph sitemap operations

The stable entry point is https://cinegraph.org/sitemap.xml as advertised in
robots.txt. Each child is a root-level /sitemap-<generation>-00001.xml.gz
file. The response is a gzip file without HTTP Content-Encoding. The XML
index is plain text served as application/xml.

## Local verification

Run `mix sitemap.generate --stats` to count eligible rows by type, then
`mix sitemap.generate` to build a local snapshot. Development defaults to
a cinegraph-sitemaps directory under the system temporary directory.
Override `:cinegraph, :sitemap_dir` for isolated runs. The production store
is selected in config/prod.exs. The tests use an isolated directory and an
in-memory HTTP transport for signed ExAws requests.

## First production rollout

1. Confirm the existing R2 credentials can read and write the dedicated
   sitemaps/ prefix in the Cinegraph bucket. Keep the bucket private where
   applicable. The application reads directly from the S3-compatible origin.
2. Before routing requests to the new version, run the following once from
   the **new** release image with its production environment and database
   connection. This is separate from application boot and migrations.

   ```sh
   bin/cinegraph eval 'Cinegraph.Release.publish_sitemap()'
   ```

   Stop rollout on failure. This command makes a real publication. Check
   the generation ID in the success log. Later deployments reuse the active
   index without regenerating it.
3. After cutover, run the audit below from a running production release.
   Repeat after replacing a container before the next nightly publication.
   Verify the public index and children through Cloudflare, including HTTP
   status, MIME types and absence of bot challenges. Check robots.txt.
   If a previous error was cached, purge just the affected URL.

   ```sh
   bin/cinegraph rpc 'Cinegraph.Workers.SitemapAuditWorker.perform(%Oban.Job{})'
   ```

   Expect `:ok`. The nightly job runs at 02:00 UTC. The public audit at
   06:15 UTC checks for a snapshot less than 28 hours old, downloads all
   children, parses the XML and checks the total. Review Oban failures and
   error log alerts. A decrease greater than 20% blocks publication. Check
   database coverage and filters before intentionally adjusting the guard.

## Recovery

Old generation files and archived indexes remain addressable. There is no
automatic deletion. Monitor storage growth and retain the active generation,
rollback candidates and any generation still referenced by cached indexes.
Do not set blanket age expiry on the prefix. Failed builds may leave
unreferenced objects. A failed readback after the final write can mean the
new snapshot is already live. Inspect the active index before retrying.

To restore a prior generation use the 32-character ID from its publication
log or shard filename. This verifies the archived snapshot and conditionally
replaces the live index. It keeps the original publication timestamp.

```sh
bin/cinegraph rpc 'Cinegraph.Sitemap.Publisher.restore("REPLACE_WITH_GENERATION_ID")'
```

On a conflict inspect the current publication before proceeding. Allow up
to five minutes for cached indexes to expire. Re-run the public audit and
schedule a fresh publication if the restored version is stale.

## Search Console after public verification

Confirm access to the cinegraph.org domain property with the existing owner
or verify via DNS if necessary. Record baseline coverage privately. Check
existing submissions before submitting the root index. Confirm Google reads
the index and discovers its children. Inspect example movie, person, list,
award and hub pages for HTML, internal links, crawl permission, selected
canonical, redirects, soft 404s and thin content. Review Page indexing,
Crawl stats, Manual actions and Security issues. Recheck after 7 and 28 days.
Generated URL counts measure discovery opportunities, not Google indexing.
