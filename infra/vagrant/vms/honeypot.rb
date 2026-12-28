def configure_honeypot(config)
  settings = VM_RESOURCES["honeypot"]
  return unless settings[:enabled]

  config.vm.define "honeypot" do |node|
    build = settings[:build_image]
    node.vm.box = "bento/ubuntu-24.04"
    node.vm.hostname = "honeypot"
    node.vm.synced_folder "..", "/vagrant", disabled: true
    node.vm.network "private_network", ip: settings[:ip], netmask: "255.255.255.0",
                    auto_config: build, virtualbox__intnet: "honeypot-lab"

    if build
      node.vm.network "forwarded_port", id: "ssh", guest: 22, host: settings[:ssh_host_port],
                      host_ip: "127.0.0.1", auto_correct: false
      node.vm.provision "shell", path: File.expand_path("../honeypot/install.sh", __dir__),
                        args: [settings[:ip], settings[:tester_ip]]
    else
      node.vm.communicator = "none"
    end

    node.vm.provider "virtualbox" do |provider|
      provider.name = "homelab-honeypot"
      provider.cpus = settings[:cpus]
      provider.memory = settings[:memory]
      provider.gui = !build
      if !build && settings[:serial_events]
        provider.customize ["modifyvm", :id, "--uart2", "0x2F8", "3",
                            "--uartmode2", "client", '\\\\.\pipe\homelab-cowrie']
      else
        provider.customize ["modifyvm", :id, "--uart2", "off"]
      end
      # Adapter 1 is the Vagrant NAT adapter. Guest management is console-only in lab mode.
      provider.customize ["modifyvm", :id, "--nic1", "none"] unless build
    end
  end
end
