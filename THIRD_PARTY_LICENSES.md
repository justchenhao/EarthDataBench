# Third-party licenses and provenance

EarthDataBench includes references to many independently published scientific
datasets, papers, models, and software libraries. Their licenses are not replaced
by this repository's Apache License 2.0.

Before redistribution, check each case's source metadata and the original provider's
terms. In particular:

- Public production inputs (`pub/`) retain their provider licenses and attribution
  requirements. Examples include Copernicus/ERA5-Land, PMLv2, MODIS, and other
  scientific data products.
- Private validation evidence (`priv/`) is access-controlled and must not be
  redistributed as public agent input.
- Third-party software dependencies retain their own licenses; see each task's
  Dockerfile and environment configuration for dependency versions.
- Paper text and citation identifiers are provenance only. Copyright in source
  papers remains with their respective authors and publishers.

Per-case provenance is available in each task's `task.toml` and the Hugging Face
`manifest.json`. Do not infer a single license for the entire data collection.
