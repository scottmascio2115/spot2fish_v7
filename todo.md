## Deploy to GoDady Initiative

- Copy data from spot2fish to new spot2fish
 - verify count of records in old spot2fish
 - heroku pg:copy spot2fish::HEROKU_POSTGRESQL_CRIMSON_URL DATABASE_URL --app integration-spot2fish
 - verify count of records in new spot2fish
- Test features
- Update dns
- Delete old spot2fish
