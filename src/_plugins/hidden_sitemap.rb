# Exclude hidden pages and posts from jekyll-sitemap without needing to repeat `sitemap: false`
Jekyll::Hooks.register :site, :post_read do |site|
  (site.documents + site.pages).each do |doc|
    doc.data["sitemap"] = false if doc.data["hidden"] == true
  end
end
