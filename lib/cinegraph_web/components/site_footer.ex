defmodule CinegraphWeb.SiteFooter do
  @moduledoc "Shared Compact signature footer for public Cinegraph pages."
  use CinegraphWeb, :html

  def footer(assigns) do
    ~H"""
    <footer class="cg-footer" id="site-footer">
      <div class="cg-footer-inner">
        <div class="cg-footer-top">
          <div class="cg-footer-intro">
            <a href={~p"/"} aria-label="Cinegraph home" class="cg-footer-identity">
              <CinegraphWeb.BrandLogo.logo id="cg-site-footer" class="h-7" />
            </a>
            <p>The video store clerk for the streaming era.</p>
          </div>
          <nav aria-label="Cinegraph footer" class="cg-footer-nav">
            <a href={~p"/movies"}>Movies</a>
            <a href={~p"/people"}>People</a>
            <a href={~p"/lists"}>Lists</a>
            <a href={~p"/awards"}>Awards</a>
            <a href={~p"/six-degrees"}>Six Degrees</a>
          </nav>
        </div>
        <nav aria-label="Other projects in the family" class="cg-footer-network">
          <p>Elsewhere in the family</p>
          <ul role="list" class="cg-footer-logos">
            <li>
              <a href="https://cirqus.co">
                <img src={~p"/images/brand/family/cirqus.png"} alt="Cirqus" loading="lazy" />
              </a>
            </li>
            <li>
              <a href="https://evenchilada.com">
                <img src={~p"/images/brand/family/evenchilada.png"} alt="Evenchilada" loading="lazy" />
              </a>
            </li>
            <li>
              <a href="https://goodturns.co">
                <img src={~p"/images/brand/family/goodturns.svg"} alt="Goodturns" loading="lazy" />
              </a>
            </li>
            <li>
              <a href="https://quizadvisor.com">
                <img src={~p"/images/brand/family/quizadvisor.svg"} alt="QuizAdvisor" loading="lazy" />
              </a>
            </li>
            <li>
              <a href="https://wombie.com">
                <img
                  src={~p"/images/brand/family/wombie.svg"}
                  alt=""
                  class="cg-footer-wombie"
                  loading="lazy"
                /><span>Wombie</span>
              </a>
            </li>
          </ul>
        </nav>
        <div class="cg-footer-end">
          <p>Cinema is better connected.</p>
          <a href="https://razrfly.com" class="cg-footer-credit" aria-label="A project by Razrfly">
            <span>A project by</span>
            <img
              class="cg-footer-credit-light"
              src={~p"/images/brand/family/razrfly.svg"}
              alt="Razrfly"
              loading="lazy"
            />
            <img
              class="cg-footer-credit-dark"
              src={~p"/images/brand/family/razrfly-dark.svg"}
              alt=""
              loading="lazy"
            />
          </a>
        </div>
      </div>
    </footer>
    """
  end
end
