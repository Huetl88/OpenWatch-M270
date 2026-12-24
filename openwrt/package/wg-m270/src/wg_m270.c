// SPDX-License-Identifier: GPL-2.0

#include <linux/module.h>
#include <linux/ktime.h>
#include <linux/delay.h>
#include <linux/kernel.h>
#include <linux/phy.h>
#include <linux/mdio.h>
#include <linux/device.h>
#include <linux/netdevice.h>
#include <linux/platform_data/mv88e6xxx.h>
#include <net/net_namespace.h>

#define BUS_ID "ixgbe-mdio-0000:06:00.0"
#define CPU_NETDEV "eth0"
#define SWITCH_ADDR 0
#define M270_ID_ATTEMPTS 5
#define M270_ID_RETRY_MS 100

static bool m270_debug;
module_param(m270_debug, bool, 0644);
MODULE_PARM_DESC(m270_debug, "Print initialization timings");

static int cpu_port = 9;
module_param(cpu_port, int, 0444);
MODULE_PARM_DESC(cpu_port, "Marvell CPU port: 9 or 10");

static char *cpu_netdev = CPU_NETDEV;
module_param(cpu_netdev, charp, 0444);
MODULE_PARM_DESC(cpu_netdev, "Intel conduit: eth0 or eth1");

static bool dual_cpu;
module_param(dual_cpu, bool, 0444);
MODULE_PARM_DESC(dual_cpu, "Experimental dual CPU topology (requires patched mv88e6xxx)");

static struct mii_bus *m270_bus;
static struct mdio_device *m270_switch;
static struct net_device *m270_cpu;
static struct net_device *m270_cpu2;

static struct dsa_mv88e6xxx_pdata m270_pdata = {
    .compatible = "marvell,mv88e6190",
    .enabled_ports = 0x03fe,
    .irq = 0,
    .netdev_borrowed = true,

    .cd = {
        .sw_addr = SWITCH_ADDR,
        .port_names = {
            [0] = NULL,
            [1] = "lan1",
            [2] = "lan2",
            [3] = "lan3",
            [4] = "lan4",
            [5] = "lan5",
            [6] = "lan6",
            [7] = "lan7",
            [8] = "lan8",
            [9] = "cpu",
            [10] = NULL,
        },
    },
};

static int wg_m270_bus_match(struct device *dev,
                            const struct device_driver *drv)
{
    return strcmp(drv->name, "mv88e6085") == 0;
}

/*
 * Retry only the initial read, before any switch setup or register writes.
 * A busy semaphore can be cleared by the Intel driver's recovery path.
 * Never retry the entire DSA probe after it may have changed switch state.
 */
static int wg_m270_read_switch_id(struct mii_bus *bus)
{
    int attempt, id;

    for (attempt = 1; attempt <= M270_ID_ATTEMPTS; attempt++) {
        id = mdiobus_read(bus, SWITCH_ADDR, 3);
        if (id >= 0) {
            if ((id & 0xfff0) == 0x1900)
                pr_info("M270-READY: Switch ID 0x%04x on attempt %d/%d\n",
                        id, attempt, M270_ID_ATTEMPTS);
            return id;
        }

        if (id != -EBUSY && id != -EAGAIN && id != -ETIMEDOUT)
            return id;

        pr_warn("M270-READY: Switch ID read failed: %d (attempt %d/%d)\n",
                id, attempt, M270_ID_ATTEMPTS);
        if (attempt < M270_ID_ATTEMPTS)
            msleep(M270_ID_RETRY_MS);
    }

    return id;
}

static int __init wg_m270_init(void)
{
    int ret;
    int id;
    ktime_t start;

    if (cpu_port != 9 && cpu_port != 10)
        return -EINVAL;
    if (strcmp(cpu_netdev, "eth0") && strcmp(cpu_netdev, "eth1"))
        return -EINVAL;

    if (dual_cpu && (cpu_port != 9 || strcmp(cpu_netdev, "eth0")))
        return -EINVAL;

    /* Only explicitly opt in to registering both CPU conduits. */
    m270_pdata.enabled_ports = 0x01fe | BIT(cpu_port);
    m270_pdata.cd.port_names[9] = cpu_port == 9 ? "cpu" : NULL;
    m270_pdata.cd.port_names[10] = cpu_port == 10 ? "cpu" : NULL;

    if (dual_cpu) {
        m270_pdata.enabled_ports |= BIT(10);
        m270_pdata.cd.port_names[10] = "cpu";
    }

    pr_info("M270-DSA: Initializing switch: cpu_port=%d conduit=%s dual_cpu=%d\n",
            cpu_port, cpu_netdev, dual_cpu);

    start = ktime_get();
    m270_bus = mdio_find_bus(BUS_ID);
    if (m270_debug)
        pr_info("M270-TIME: mdio_find_bus took %lld ms\n",
                (long long)ktime_ms_delta(ktime_get(), start));

    if (!m270_bus) {
        pr_err("M270-DSA: MDIO bus not found\n");
        return -ENODEV;
    }

    start = ktime_get();
    id = wg_m270_read_switch_id(m270_bus);
    if (m270_debug)
        pr_info("M270-TIME: mdiobus_read took %lld ms\n",
                (long long)ktime_ms_delta(ktime_get(), start));

    if (id < 0) {
        pr_err("M270-DSA: Switch ID read failed: %d\n", id);
        ret = id;
        goto err_bus;
    }
    if ((id & 0xfff0) != 0x1900) {
        pr_err("M270-DSA: Unexpected switch ID: %x\n", id);
        ret = -ENODEV;
        goto err_bus;
    }

    pr_info("M270-DSA: Marvell 88E6190 revision %d\n",
            id & 0xf);

    start = ktime_get();
    m270_cpu = dev_get_by_name(&init_net, cpu_netdev);
    if (m270_debug)
        pr_info("M270-TIME: dev_get_by_name took %lld ms\n",
                (long long)ktime_ms_delta(ktime_get(), start));

    if (!m270_cpu) {
        pr_err("M270-DSA: CPU interface not found\n");
        ret = -ENODEV;
        goto err_bus;
    }

    m270_pdata.netdev = m270_cpu;
    m270_pdata.cd.netdev[cpu_port] = &m270_cpu->dev;
    if (dual_cpu) {
        m270_cpu2 = dev_get_by_name(&init_net, "eth1");
        if (!m270_cpu2) {
            pr_err("M270-DSA: Second CPU interface eth1 not found\n");
            ret = -ENODEV;
            goto err_cpu;
        }

        m270_pdata.cd.netdev[10] = &m270_cpu2->dev;
    }
    m270_pdata.cd.host_dev = &m270_bus->dev;

    start = ktime_get();
    m270_switch = mdio_device_create(m270_bus, SWITCH_ADDR);
    if (m270_debug)
        pr_info("M270-TIME: mdio_device_create took %lld ms\n",
                (long long)ktime_ms_delta(ktime_get(), start));

    if (IS_ERR(m270_switch)) {
        ret = PTR_ERR(m270_switch);
        goto err_cpu;
    }

    strscpy(m270_switch->modalias, "mv88e6085",
            sizeof(m270_switch->modalias));

    m270_switch->dev.platform_data = &m270_pdata;
    m270_switch->bus_match = wg_m270_bus_match;
    /* Platform retains both references; the DSA core takes its own. */

    start = ktime_get();
    ret = mdio_device_register(m270_switch);
    if (m270_debug)
        pr_info("M270-TIME: mdio_device_register took %lld ms\n",
                (long long)ktime_ms_delta(ktime_get(), start));

    if (ret) {
        mdio_device_free(m270_switch);
        goto err_cpu;
    }

    pr_info("M270-DSA: MDIO device registered\n");

    if (!m270_switch->dev.driver) {
        pr_err("M270-DSA: Switch driver not bound\n");
        mdio_device_remove(m270_switch);
        mdio_device_free(m270_switch);
        ret = -ENODEV;
        goto err_cpu;
    }

    return 0;

err_cpu:
    if (m270_cpu2)
        dev_put(m270_cpu2);
    dev_put(m270_cpu);

err_bus:
    put_device(&m270_bus->dev);
    return ret;
}

static void __exit wg_m270_exit(void)
{
    mdio_device_remove(m270_switch);
    mdio_device_free(m270_switch);

    if (m270_cpu2)
        dev_put(m270_cpu2);
    dev_put(m270_cpu);
    put_device(&m270_bus->dev);

    pr_info("M270-DSA: Module unloaded\n");
}

module_init(wg_m270_init);
module_exit(wg_m270_exit);

MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("WatchGuard M270 Marvell DSA platform driver");
MODULE_VERSION("0.14a");

MODULE_SOFTDEP("pre: ixgbe mv88e6xxx");
