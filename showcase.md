---
layout: showcase
title: PFCL Laboratory Showcase
permalink: /showcase/
# Set to true to show the available student projects again.
show_projects: false
---

<div id="showcase-slider" class="showcase-slider">

  {% assign empty_array = '' | split: '' %}

  {% comment %} ========================================================= {% endcomment %}
  {% comment %} --- Available Student Projects (Native + Aggregated) ---   {% endcomment %}
  {% comment %} ========================================================= {% endcomment %}
  {% assign native_projects = site.projects | where: 'published', true | where: 'recruitment_status', 'available' | where_exp: 'p', 'p.external != true' | sort: 'order' %}
  {% assign generated_projects = site.data.generated.projects | default: empty_array | where: 'recruitment_status', 'available' | sort_natural: 'title' %}
  {% assign all_projects = native_projects | concat: generated_projects %}
  {% unless page.show_projects %}{% assign all_projects = empty_array %}{% endunless %}

  {% for project in all_projects %}
    {% assign own_img = project.thumbnail | default: project.image | default: nil %}
    {% include showcase_fallback_logo.html lab_id=project.lab_id %}
    {% assign hero_img = own_img | default: fallback_logo %}

    <article class="showcase-slide" data-category="STUDENT PROJECT" data-accent="emerald">
      <div class="showcase-hero-layer">
        <img src="{{ hero_img | escape }}" alt="" class="showcase-hero-bg" loading="lazy">
        <div class="showcase-hero-scrim"></div>
      </div>

      <div class="showcase-slide-content">
        <div class="showcase-category-ribbon ribbon-project">
          <h1 class="showcase-ribbon-title">Project for students</h1>
        </div>

        <div class="showcase-slide-text">
          <div class="showcase-tags-strip">
            <span class="showcase-tag-item tag-lab"><i class="fas fa-flask mr-1"></i>{{ project.source_name | default: 'PFCL' }}</span>
            {% if project.advisor_names and project.advisor_names.size > 0 %}
              <span class="showcase-tag-item tag-advisor"><i class="fas fa-user mr-1"></i>Advisor: {{ project.advisor_names | join: ', ' }}</span>
            {% endif %}
            {% if project.duration %}
              <span class="showcase-tag-item tag-duration"><i class="far fa-clock mr-1"></i>{{ project.duration }}</span>
            {% elsif project.student_levels %}
              <span class="showcase-tag-item tag-level"><i class="fas fa-graduation-cap mr-1"></i>{{ project.student_levels | join: ', ' | upcase }}</span>
            {% endif %}
          </div>

          <h2 class="showcase-title">{{ project.title }}</h2>

          <p class="showcase-summary">{{ project.summary }}</p>

          {% if project.prerequisites and project.prerequisites.size > 0 %}
            <div class="showcase-requirements">
              {% for prereq in project.prerequisites %}
                <span class="showcase-tag-item tag-prereq"><i class="fas fa-check-circle mr-1"></i>{{ prereq }}</span>
              {% endfor %}
            </div>
          {% endif %}
        </div>

        <div class="showcase-slide-visual">
          <div class="showcase-visual-frame">
            <img src="{{ hero_img | escape }}" alt="{{ project.title | escape }}" class="showcase-visual-img{% unless own_img %} is-logo{% endunless %}" loading="lazy">
          </div>
        </div>
      </div>
    </article>
  {% endfor %}

  {% comment %} ========================================================= {% endcomment %}
  {% comment %} --- News & Publications (Native + Aggregated) ---          {% endcomment %}
  {% comment %} ========================================================= {% endcomment %}
  {% assign native_news = site.news | where: 'show_on_showcase', true | sort: 'date' | reverse %}
  {% assign generated_updates = site.data.generated.updates | default: empty_array | where: 'show_on_showcase', true | sort: 'date' | reverse | slice: 0, 15 %}
  {% assign all_updates = native_news | concat: generated_updates %}

  {% for item in all_updates %}
    {% assign is_pub = false %}
    {% if item.category == 'publication' or item.category == 'research-highlight' %}
      {% assign is_pub = true %}
    {% endif %}

    {% assign own_img = item.image | default: nil %}
    {% include showcase_fallback_logo.html lab_id=item.lab_id %}
    {% assign hero_img = own_img | default: fallback_logo %}

    {% comment %} First pages of the papers in this item, made by scripts/render_paper_teasers.rb. {% endcomment %}
    {% assign paper_imgs = empty_array %}
    {% unless own_img %}
      {% assign teasers = site.data.generated.teasers %}
      {% if item.publication_id and teasers[item.publication_id] %}
        {% assign paper_imgs = paper_imgs | push: teasers[item.publication_id] %}
      {% endif %}
      {% for paper in item.papers %}
        {% if teasers[paper.title] and paper_imgs.size < 2 %}{% assign paper_imgs = paper_imgs | push: teasers[paper.title] %}{% endif %}
      {% endfor %}
    {% endunless %}

    <article class="showcase-slide" data-category="{% if is_pub %}RESEARCH PUBLICATION{% else %}LAB NEWS{% endif %}" data-accent="{% if is_pub %}cyan{% else %}amber{% endif %}">
      <div class="showcase-hero-layer">
        <img src="{{ hero_img | escape }}" alt="" class="showcase-hero-bg" loading="lazy">
        <div class="showcase-hero-scrim"></div>
      </div>

      <div class="showcase-slide-content">
        <div class="showcase-category-ribbon {% if is_pub %}ribbon-publication{% else %}ribbon-news{% endif %}">
          <h1 class="showcase-ribbon-title">
            {% if is_pub %}Publication{% else %}News{% endif %}
          </h1>
        </div>

        <div class="showcase-slide-text is-post">
          <div class="showcase-tags-strip">
            <span class="showcase-tag-item tag-lab"><i class="fas fa-flask mr-1"></i>{{ item.source_name | default: 'PFCL' }}</span>
            {% if item.posted_by %}
              <span class="showcase-tag-item tag-advisor"><i class="fas fa-user mr-1"></i>Posted by {{ item.posted_by }}</span>
            {% endif %}
            {% assign date_format = '%B %-d, %Y' %}
            {% if item.date_precision == 'month' %}{% assign date_format = '%B %Y' %}{% endif %}
            <span class="showcase-tag-item tag-date"><i class="far fa-calendar-alt mr-1"></i>{{ item.date | date: date_format }}</span>
          </div>

          {% comment %} When the excerpt only repeats the title, show the text once, in full. {% endcomment %}
          {% assign title_text = item.title | strip | downcase %}
          {% assign excerpt_text = item.excerpt | strip | downcase %}
          {% if title_text == excerpt_text %}
            {% capture post_html %}{% include showcase_post_text.html item=item %}{% endcapture %}
            <h2 class="showcase-title is-full{% if post_html contains 'showcase-quote' or title_text.size > 140 %} is-parts{% endif %}{% if post_html contains 'showcase-quote' and title_text.size > 140 %} is-long{% endif %}">{{ post_html }}</h2>
          {% else %}
            <h2 class="showcase-title">{{ item.title }}</h2>

            <p class="showcase-summary">{{ item.excerpt }}</p>
          {% endif %}
        </div>

        <div class="showcase-slide-visual">
          <div class="showcase-visual-frame">
            {% if paper_imgs.size > 0 %}
              <div class="showcase-papers">
                {% for paper_img in paper_imgs %}
                  <img src="{{ paper_img | escape }}" alt="First page of the paper" class="showcase-paper-img" loading="lazy">
                {% endfor %}
              </div>
            {% else %}
              <img src="{{ hero_img | escape }}" alt="{{ item.title | escape }}" class="showcase-visual-img{% unless own_img %} is-logo{% endunless %}" loading="lazy">
            {% endif %}
          </div>
        </div>
      </div>
    </article>
  {% endfor %}

</div>
